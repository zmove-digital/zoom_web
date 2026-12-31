$secret = "6fda5a81e297d204d2cb1b47838c444a3131fa3552e15245395a52ea15787f3d"
$paymentId = "999888777"
$requestId = "req_test_hmac_001"

# Timestamp Unix correto
$utcNow = (Get-Date).ToUniversalTime()
$epoch = Get-Date "1970-01-01 00:00:00Z"
$ts = [Math]::Floor(($utcNow - $epoch).TotalSeconds)

# Manifesto
$manifest = "id:$paymentId;request-id:$requestId;ts:$ts;"

# HMAC-SHA256
$encoder = [System.Text.Encoding]::UTF8
$keyBytes = $encoder.GetBytes($secret)
$messageBytes = $encoder.GetBytes($manifest)

$hmac = New-Object System.Security.Cryptography.HMACSHA256
$hmac.Key = $keyBytes
$hashBytes = $hmac.ComputeHash($messageBytes)
$signature = [BitConverter]::ToString($hashBytes).Replace("-", "").ToLower()

$signatureHeader = "ts=$ts,v1=$signature"

Write-Host "=== DADOS PARA TESTE ==="
Write-Host "Payment ID: $paymentId"
Write-Host "Request ID: $requestId"
Write-Host "Timestamp: $ts"
Write-Host "Manifest: $manifest"
Write-Host "Signature: $signature"
Write-Host "x-signature header: $signatureHeader"
Write-Host ""

$headers = @{
    "Content-Type" = "application/json"
    "x-signature" = $signatureHeader
    "x-request-id" = $requestId
}
$body = '{"type":"payment","data":{"id":' + $paymentId + '}}'

$headers | ConvertTo-Json -Depth 3 | Out-File "webhook_headers.json"
$body | Out-File "webhook_body.json"
Write-Host "Arquivos salvos."