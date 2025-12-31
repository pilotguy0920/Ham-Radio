#!/bin/bash

RMSLIST="/home/kj7dll/.local/share/pat/rmslist.json"

if [ ! -f "$RMSLIST" ]; then
  echo "RMS list not found: $RMSLIST"
  exit 1
fi

read -rp "Enter heartbeat latitude: " HB_LAT
read -rp "Enter heartbeat longitude: " HB_LON
read -rp "Enter band (80,60,40,30,20,17,15,12,10): " BAND_IN
read -rp "Enter mode (vara,varafm,ardop,packet,pactor,all): " MODE_IN

MODE_UP=$(echo "$MODE_IN" | tr '[:lower:]' '[:upper:]')

case "$BAND_IN" in
  80) LOW=3500000; HIGH=4100000; BAND_LABEL="80m" ;;
  60) LOW=5300000; HIGH=5450000; BAND_LABEL="60m" ;;
  40) LOW=7000000; HIGH=7300000; BAND_LABEL="40m" ;;
  30) LOW=10100000; HIGH=10150000; BAND_LABEL="30m" ;;
  20) LOW=14000000; HIGH=14350000; BAND_LABEL="20m" ;;
  17) LOW=18068000; HIGH=18168000; BAND_LABEL="17m" ;;
  15) LOW=21000000; HIGH=21450000; BAND_LABEL="15m" ;;
  12) LOW=24890000; HIGH=24990000; BAND_LABEL="12m" ;;
  10) LOW=28000000; HIGH=29700000; BAND_LABEL="10m" ;;
  *) echo "Invalid band"; exit 1 ;;
esac

MAX_KM=563    # 350 miles
TMP=$(mktemp)

# Extract station list (Gateways + Channels)
jq -r '
  .Gateways[] |
    . as $gw |
    $gw.GatewayChannels[] |
    [
      $gw.Callsign,
      ($gw.BaseCallsign // ""),
      ($gw.Latitude // ""),
      ($gw.Longitude // ""),
      (.SupportedModes // ""),
      (.Frequency // 0)
    ] | @tsv
' "$RMSLIST" > "$TMP"

OUT=$(mktemp)

# Process entries
while IFS=$'\t' read -r CALL BASE LAT LON MODE FREQ; do

  # Filter out missing coords
  [[ -z "$LAT" || -z "$LON" ]] && continue

  # Band filter
  if (( FREQ < LOW || FREQ > HIGH )); then continue; fi

  # Mode filter
  MODE_CLEAN=$(echo "$MODE" | tr '[:lower:]' '[:upper:]')
  if [[ "$MODE_UP" != "ALL" ]]; then
    if [[ "$MODE_CLEAN" != *"$MODE_UP"* ]]; then continue; fi
  fi

  # Distance from heartbeat station
  DIST=$(awk -v la1="$HB_LAT" -v lo1="$HB_LON" -v la2="$LAT" -v lo2="$LON" '
    BEGIN {
      pi=3.141592653589793
      R=6371
      lat1=la1*pi/180
      lon1=lo1*pi/180
      lat2=la2*pi/180
      lon2=lo2*pi/180
      dlat=lat2-lat1
      dlon=lon2-lon1
      a=sin(dlat/2)^2 + cos(lat1)*cos(lat2)*sin(dlon/2)^2
      if (a < 0) a = 0
      if (a > 1) a = 1
      c=2*atan2(sqrt(a), sqrt(1-a))
      print R*c
    }')

  DIST_INT=$(printf "%.0f" "$DIST")
  if (( DIST_INT > MAX_KM )); then continue; fi

  echo "$CALL|$LAT|$LON|$MODE|$FREQ|$BAND_LABEL|$BASE|$DIST" >> "$OUT"

done < "$TMP"

echo "Callsign   Lat        Lon        Mode            Freq(kHz)   Band   Base"
echo "-------------------------------------------------------------------------------"

sort -t"|" -k8 -n "$OUT" | head -n 15 | \
while IFS='|' read -r C LAT LON MODE FREQ BAND BASE DIST; do
  FREQ_KHZ=$(awk -v f="$FREQ" 'BEGIN{ print f/1000 }')
  printf "%-10s %-10s %-10s %-15s %-10s %-6s %-10s\n" \
    "$C" "$LAT" "$LON" "$MODE" "$FREQ_KHZ" "$BAND" "$BASE"
done

rm "$TMP" "$OUT"

