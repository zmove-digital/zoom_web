$headers = @{
    "apikey" = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRrZHpxeHJydHJjYXFreWhoeGZsIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5ODYwMzQyOSwiZXhwIjoyMTE0MTc5NDI5fQ.vl65q5J_e6u6drDkc9OU4uDKnhtrUpyzl_IY8Zdn32I"
    "Authorization" = "Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRrZHpxeHJydHJjYXFreWhoeGZsIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5ODYwMzQyOSwiZXhwIjoyMTE0MTc5NDI5fQ.vl65q5J_e6u6drDkc9OU4uDKnhtrUpyzl_IY8Zdn32I"
    "Content-Type" = "application/json"
}
$body = '{"password":"183490","email_confirm":true}'

$webRequest = [System.Net.HttpWebRequest]::Create("https://dkdzqxrrtrcaqkyhhxfl.supabase.co/auth/v1/admin/users/1e38a53f-a600-4dcb-a58c-c59ad4412028")
$webRequest.Method = "PUT"
$webRequest.ContentType = "application/json"
$webRequest.Headers["apikey"] = $headers["apikey"]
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