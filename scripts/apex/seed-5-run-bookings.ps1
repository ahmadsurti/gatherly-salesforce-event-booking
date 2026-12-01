# Fills the new seed events with bookings, requests and interested guests by running seed-2 once per batch.
# Run from the project root:  powershell -File scripts/apex/seed-5-run-bookings.ps1
$org = 'practice'
$src = Get-Content scripts/apex/seed-2-bookings.apex -Raw
function Run($name, $start, $bookings, $seatsEach, $interested, $vip, $approve) {
    $s = $src
    $s = $s -replace "String EVENT_NAME = '.*?';", ("String EVENT_NAME = '" + ($name -replace "'", "\'") + "';")
    $s = $s -replace 'Integer START = \d+;', "Integer START = $start;"
    $s = $s -replace 'Integer BOOKINGS = \d+;', "Integer BOOKINGS = $bookings;"
    $s = $s -replace 'Integer SEATS_EACH = \d+;', "Integer SEATS_EACH = $seatsEach;"
    $s = $s -replace 'List<Integer> INTERESTED = new List<Integer>\{.*?\};', "List<Integer> INTERESTED = new List<Integer>{ $interested };"
    $s = $s -replace 'List<Integer> VIP_REQUESTS = new List<Integer>\(\);', "List<Integer> VIP_REQUESTS = new List<Integer>{ $vip };"
    $s = $s -replace 'Boolean APPROVE = false;', ("Boolean APPROVE = " + $approve + ";")
    $tmp = Join-Path $env:TEMP 'seed-run.apex'
    Set-Content -Path $tmp -Value $s -Encoding ascii
    $out = sf apex run -f $tmp -o $org 2>&1 | Select-String 'Seeded|Error|Exception|FATAL'
    Write-Host "$name (start $start): $out"
}
Run 'TechSummit 2026' 0 10 4 '' '' 'false'
Run 'TechSummit 2026' 10 10 4 '' '' 'false'
Run '24-Hour Build Sprint' 0 8 4 '' '' 'false'
Run '24-Hour Build Sprint' 8 8 4 '' '' 'false'
Run '24-Hour Build Sprint' 16 7 4 '' '' 'false'
Run 'Product Builders Meetup' 0 6 3 '' '' 'false'
Run 'Startup Pitch Night' 0 6 5 '' '' 'false'
Run 'Startup Pitch Night' 6 6 5 '4, 3, 5, 2, 4' '' 'false'
Run 'Investor Networking Mixer' 0 6 3 '' '2, 2, 3' 'false'
Run 'Design Leaders Panel' 0 4 2 '3, 2' '2, 2' 'true'
Run 'Lumen 2.0 Launch' 0 8 3 '' '' 'false'
Run 'RAG Systems Masterclass' 0 5 2 '' '' 'false'
Run 'Campus Hiring Day' 0 3 2 '' '' 'false'
