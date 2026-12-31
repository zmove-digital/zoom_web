$headers = @{
    "apikey" = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRrZHpxeHJydHJjYXFreWhoeGZsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTg2MDM0MjksImV4cCI6MjExNDE3OTQyOX0.AW4bpEESLfBV8UVhOVT6NiyXE0tpOMYkLAYZocEOL-M"
}
$body = '{"email":"rodrigorezende@ymail.com","password":"183490"}'

$webRequest = [System.Net.HttpWebRequest]::Create("https://dkdzqxrrtrcaqkyhhxfl.supabase.co/auth/v1/token?grant_type=password")
$webRequest.Method = "POST"
$webRequest.ContentType = "application/json"
$webRequest.Headers["apikey"] = $headers["apikey"]
$webRequest.Timeout = 30000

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
    $result | Out-File "login_response.json"
} catch [System.Net.WebException] {
    Write-Host "WebException: $($_.Exception.Message)"
    if ($_.Exception.Response -ne $null) {
        Write-Host "Status: $([int]$_.Exception.Response.StatusCode)"
        $stream = $_.Exception.Response.GetResponseStream()
        if ($stream -ne $null) {
            $reader = New-Object System.IO.StreamReader($stream)
            $result = $reader.ReadToEnd()
            Write-Host "Body: $result"
        } else {
            Write-Host "Body: (stream vazio)"
        }
    }
} catch {
    Write-Host "Outra exceção: $($_.Exception.Message)"
}