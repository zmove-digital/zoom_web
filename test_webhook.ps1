$headers = @{
    "Content-Type" = "application/json"
    "x-signature" = "ts=1234567890,v1=invalido"
    "x-request-id" = "req_test_001"
}
$body = '{"type":"payment","data":{"id":123456789}}'
$response = Invoke-WebRequest -Uri "https://dkdzqxrrtrcaqkyhhxfl.supabase.co/functions/v1/mercadopago-webhook" -Method POST -Headers $headers -Body $body
Write-Host "Status: $($response.StatusCode)"
Write-Host "Body: $($response.Content)"