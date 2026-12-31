$headers = @{
    "apikey" = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRrZHpxeHJydHJjYXFreWhoeGZsIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5ODYwMzQyOSwiZXhwIjoyMTE0MTc5NDI5fQ.vl65q5J_e6u6drDkc9OU4uDKnhtrUpyzl_IY8Zdn32I"
    "Authorization" = "Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRrZHpxeHJydHJjYXFreWhoeGZsIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5ODYwMzQyOSwiZXhwIjoyMTE0MTc5NDI5fQ.vl65q5J_e6u6drDkc9OU4uDKnhtrUpyzl_IY8Zdn32I"
    "Content-Type" = "application/json"
}
$body = '{"email":"rodrigorezende@ymail.com","password":"183490","email_confirm":true}'

try {
    $response = Invoke-WebRequest -Uri "https://dkdzqxrrtrcaqkyhhxfl.supabase.co/auth/v1/admin/users" -Method POST -Headers $headers -Body $body
    Write-Host "Status: $($response.StatusCode)"
    Write-Host "Body: $($response.Content)"
} catch {
    Write-Host "Status: $($_.Exception.Response.StatusCode.value__)"
    $stream = $_.Exception.Response.GetResponseStream()
    $reader = New-Object System.IO.StreamReader($stream)
    $responseBody = $reader.ReadToEnd()
    Write-Host "Body: $responseBody"
}