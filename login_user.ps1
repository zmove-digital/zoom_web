$headers = @{
    "apikey" = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRrZHpxeHJydHJjYXFreWhoeGZsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTg2MDM0MjksImV4cCI6MjExNDE3OTQyOX0.AW4bpEESLfBV8UVhOVT6NiyXE0tpOMYkLAYZocEOL-M"
    "Content-Type" = "application/json"
}
$body = '{"email":"rodrigorezende@ymail.com","password":"183490"}'

try {
    $response = Invoke-WebRequest -Uri "https://dkdzqxrrtrcaqkyhhxfl.supabase.co/auth/v1/token?grant_type=password" -Method POST -Headers $headers -Body $body
    Write-Host "Status: $($response.StatusCode)"
    Write-Host "Body: $($response.Content)"
    $response.Content | Out-File "login_response.json"
} catch {
    Write-Host "Erro: $($_.Exception.Message)"
    Write-Host "Status: $($_.Exception.Response.StatusCode.value__)"
    if ($_.Exception.Response -ne $null) {
        $stream = $_.Exception.Response.GetResponseStream()
        $reader = New-Object System.IO.StreamReader($stream)
        $responseBody = $reader.ReadToEnd()
        Write-Host "Body: $responseBody"
    }
}