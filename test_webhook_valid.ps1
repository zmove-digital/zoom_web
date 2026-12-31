$headers = @{
    "Content-Type" = "application/json"
    "x-signature" = "ts=1798630774,v1=f2a1cb3f05506e42b4ac908dc62b758498e70474d259c27cbda1d817fa6e072c"
    "x-request-id" = "req_test_hmac_001"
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