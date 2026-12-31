$headers = @{
    "Authorization" = "Bearer eyJhbGciOiJFUzI1NiIsImtpZCI6ImUxNDQ2ZDlhLWU2MmItNDNlNC04OWExLTY4NzVlYjM0YzIwMiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJodHRwczovL2RrZHpxeHJydHJjYXFreWhoeGZsLnN1cGFiYXNlLmNvL2F1dGgvdjEiLCJzdWIiOiIxZTM4YTUzZi1hNjAwLTRkY2ItYTU4Yy1jNTlhZDQ0MTIwMjgiLCJhdWQiOiJhdXRoZW50aWNhdGVkIiwiZXhwIjoxNzk4NjI4MzkwLCJpYXQiOjE3OTg2MjQ3OTAsImVtYWlsIjoicm9kcmlnb3JlemVuZGVAeW1haWwuY29tIiwicGhvbmUiOiIiLCJhcHBfbWV0YWRhdGEiOnsicHJvdmlkZXIiOiJlbWFpbCIsInByb3ZpZGVycyI6WyJlbWFpbCJdfSwidXNlcl9tZXRhZGF0YSI6eyJlbWFpbF92ZXJpZmllZCI6dHJ1ZX0sInJvbGUiOiJhdXRoZW50aWNhdGVkIiwiYWFsIjoiYWFsMSIsImFtciI6W3sibWV0aG9kIjoicGFzc3dvcmQiLCJ0aW1lc3RhbXAiOjE3OTg2MjQ3OTB9XSwic2Vzc2lvbl9pZCI6ImYzZDk5MmUxLTkxMWItNDRlMC1iNTczLWJlZmZlNDIwNWZiZiIsImlzX2Fub255bW91cyI6ZmFsc2V9.p-kLHGuG1f1hNEJfoz7jNLTPS_tzhfeBUTf1sXRVVofHZn_G16GhIVNEhffwxWzKd4DaOOlwuKO0cmpJ7zqvzw"
    "Content-Type" = "application/json"
}
$body = '{}'

$webRequest = [System.Net.HttpWebRequest]::Create("https://dkdzqxrrtrcaqkyhhxfl.supabase.co/functions/v1/create-pix-payment")
$webRequest.Method = "POST"
$webRequest.ContentType = "application/json"
$webRequest.Headers["Authorization"] = $headers["Authorization"]

$bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($body)
$webRequest.ContentLength = $bodyBytes.Length
$requestStream = $webRequest.GetRequestStream()
$requestStream.Write($bodyBytes, 0, $bodyBytes.Length)
$requestStream.Close()

try {
    $response = $webRequest.GetResponse()
    $stream = $response.GetResponseStream()
    $reader = New-Object System.IO.StreamReader($stream)
    $result = $reader.ReadToEnd()
    Write-Host "Status: $([int]$response.StatusCode)"
    Write-Host "Body: $result"
    $result | Out-File "pix_response.json"
} catch [System.Net.WebException] {
    Write-Host "Erro: $($_.Exception.Message)"
    if ($_.Exception.Response -ne $null) {
        Write-Host "Status: $([int]$_.Exception.Response.StatusCode)"
        $stream = $_.Exception.Response.GetResponseStream()
        if ($stream -ne $null) {
            $reader = New-Object System.IO.StreamReader($stream)
            $result = $reader.ReadToEnd()
            Write-Host "Body: $result"
        } else {
            Write-Host "Body: (vazio)"
        }
    }
}