#!/bin/sh
# Run on a target iMac during a visit. Writes a report to the Desktop.
# Plain /bin/sh so it works on OS X 10.10.
OUT="$HOME/Desktop/oldbrowser-machine-$(scutil --get ComputerName | tr ' ' '_')-$(date +%Y%m%d).txt"
{
  echo "== sw_vers"; sw_vers
  echo "== cpu"; sysctl -n machdep.cpu.brand_string; sysctl -n machdep.cpu.features machdep.cpu.leaf7_features 2>/dev/null
  echo "== hardware"; system_profiler SPHardwareDataType
  echo "== displays/gpu"; system_profiler SPDisplaysDataType
  echo "== storage"; system_profiler SPStorageDataType SPSerialATADataType 2>/dev/null | grep -E 'Medium Type|Solid State|Model|Capacity|Free|Mount Point'
  echo "== memory"; system_profiler SPMemoryDataType | grep -E 'Size|Type|Speed'
  echo "== vm"; vm_stat; sysctl vm.swapusage
  echo "== apps"; ls /Applications
} > "$OUT" 2>&1
echo "Saved $OUT"
