#!/usr/bin/env bash
# build_case235354.sh - builds the synthetic, fully authorised evidence image for the lab.
# Needs: dosfstools, mtools, libfaketime, util-linux (sfdisk). Run on Linux (SIFT / Ubuntu / WSL2).
set -euo pipefail
export TZ=UTC
OUT="${1:-suspect_usb_source.dd}"
FT=/usr/lib/x86_64-linux-gnu/faketime/libfaketime.so.1
W=$(mktemp -d)

# 1. Content of the files (plain text, so hashes are reproducible)
mkdir -p "$W/Documents" "$W/Personal"
cat > "$W/Documents/Q3_Pricing_Sheet.csv" <<'T'
product,unit_price_egp,discount_tier
Router-X1,4200,A
Switch-S24,6800,B
Gateway-G9,9100,A
T
cat > "$W/Documents/Client_List_2026.csv" <<'T'
client,contact,contract_value_egp
Nile Foods,m.samir@example.test,1250000
Delta Pharma,h.adel@example.test,2400000
Giza Steel,r.nabil@example.test,980000
T
cat > "$W/Documents/Merger_Plan_CONFIDENTIAL.txt" <<'T'
CONFIDENTIAL - Board only
Project Lotus: proposed acquisition of Cairo Freight Co.
Target announcement: Q4 2026
T
cat > "$W/Documents/Salary_Review_2026.csv" <<'T'
employee_id,band,proposed_raise_pct
E-1001,B3,6
E-1002,B4,8
E-1003,B2,4
T
cat > "$W/Personal/CV_Draft.txt" <<'T'
Omar Hassan - Network Engineer - CV draft
T
cp "$W/Documents/Client_List_2026.csv" "$W/Personal/Holiday_Budget.jpg"   # renamed file: CSV with a .jpg extension

# 2. Original "last written" times (as they were on the company file server)
touch -d "2026-03-02 09:15:00" "$W/Documents/Q3_Pricing_Sheet.csv"
touch -d "2026-04-10 14:30:00" "$W/Documents/Client_List_2026.csv" "$W/Personal/Holiday_Budget.jpg"
touch -d "2026-05-05 11:00:00" "$W/Documents/Merger_Plan_CONFIDENTIAL.txt"
touch -d "2026-05-12 16:45:00" "$W/Documents/Salary_Review_2026.csv"
touch -d "2026-01-20 08:00:00" "$W/Personal/CV_Draft.txt"

# 3. 64 MiB disk, MBR, one FAT32 partition at sector 2048
fk() { FAKETIME="$1" FAKETIME_DONT_FAKE_MONOTONIC=1 FAKE_STAT=0 LD_PRELOAD=$FT "${@:2}"; }   # run a command at a faked clock (file times stay real)
rm -f "$OUT"; truncate -s 64M "$OUT"
printf 'label: dos\nlabel-id: 0x00235354\nstart=2048, type=c\n' | sfdisk --quiet "$OUT"
fk "2026-05-20 08:00:00" mkfs.vfat -F 32 -n NILEUSB -i 23535401 -S 512 -R 32 --offset 2048 "$OUT" >/dev/null
export MTOOLS_SKIP_CHECK=1
IMG="$OUT@@1048576"

# 4. Copy session on 2026-05-28 17:42-17:46 (created time = copy time, written time = original)
fk "2026-05-28 17:41:00" mmd -i "$IMG" ::Documents ::Personal
fk "2026-05-28 17:42:10" mcopy -m -i "$IMG" "$W/Documents/Q3_Pricing_Sheet.csv"           ::Documents/
fk "2026-05-28 17:42:40" mcopy -m -i "$IMG" "$W/Documents/Client_List_2026.csv"           ::Documents/
fk "2026-05-28 17:43:15" mcopy -m -i "$IMG" "$W/Documents/Merger_Plan_CONFIDENTIAL.txt"   ::Documents/
fk "2026-05-28 17:43:50" mcopy -m -i "$IMG" "$W/Documents/Salary_Review_2026.csv"         ::Documents/
fk "2026-05-28 17:44:20" mcopy -m -i "$IMG" "$W/Personal/Holiday_Budget.jpg"              ::Personal/
fk "2026-05-28 17:45:05" mcopy -m -i "$IMG" "$W/Personal/CV_Draft.txt"                    ::Personal/

# 4b. mtools stamps the copy time into the "written" field under a faked clock, so restore the original
#     last-written times (what the files showed on the company server) directly in the directory entries.
python3 - "$OUT" <<'PY'
import sys, struct
img = bytearray(open(sys.argv[1], 'rb').read())
want = [(90, (2026,3,2,9,15,0)), (154, (2026,4,10,14,30,0)), (112, (2026,5,5,11,0,0)),
        (72, (2026,5,12,16,45,0)), (154, (2026,4,10,14,30,0)), (42, (2026,1,20,8,0,0))]   # copy order
sizes = {w[0] for w in want}
found = []
for off in range(1048576, len(img) - 32, 32):
    e = img[off:off+32]
    if e[11] == 0x20 and e[0] not in (0, 0xE5):
        size = struct.unpack('<I', e[28:32])[0]
        clus = (struct.unpack('<H', e[20:22])[0] << 16) | struct.unpack('<H', e[26:28])[0]
        if size in sizes and clus >= 2: found.append((clus, off))
found.sort()
assert [struct.unpack('<I', img[o+28:o+32])[0] for _, o in found] == [w[0] for w in want], 'unexpected layout'
for (_, off), (_, (y, mo, d, h, mi, sec)) in zip(found, want):
    struct.pack_into('<HH', img, off + 22, (h << 11) | (mi << 5) | (sec // 2), ((y - 1980) << 9) | (mo << 5) | d)
open(sys.argv[1], 'wb').write(img)
PY

# 5. Clean-up attempt: two files deleted (FAT keeps no deletion time; the data clusters are not wiped)
fk "2026-05-28 17:52:30" mdel -i "$IMG" ::Documents/Merger_Plan_CONFIDENTIAL.txt
fk "2026-05-28 17:52:45" mdel -i "$IMG" ::Documents/Salary_Review_2026.csv

rm -rf "$W"
echo "Built $OUT"; sha256sum "$OUT"
