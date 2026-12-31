$headers = @{
    "Content-Type" = "application/json"
    "x-signature" = "ts=1798630879,v1=4f366fc7a9cd56f1979783457a508d95dd49e504c37e94011ff1aa43265b5cf0"
    "x-request-id" = "req_test_hmac_002"
}
$body = '{"type":"payment","data":{"id":999888777}}'

try {
    $response = Invoke-WebRequest -Uri "https://dkdzqxrrtrcaqkyhhxfl.supabase.co/functions/v1/mercadopago-webhook" -Method POST -Headers $headers -Body $body
    Write-Host "Status: $($response.StatusCode)"
    Write-Host "Body: $($response.Content)"
} catch {
    Write-Host "Status: $($_.Exception.Response.StatusCode.value__)"
    $stream = $_.Exception.Response.GetResponseStream()
    $reader = New-Object System.IO.StreamReader($stream)
    $responseBody = $reader.ReadToEnd()
    Write-Host "Body: $responseBody"
}