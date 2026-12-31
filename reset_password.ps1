$headers = @{
    "apikey" = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRrZHpxeHJydHJjYXFreWhoeGZsIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5ODYwMzQyOSwiZXhwIjoyMTE0MTc5NDI5fQ.vl65q5J_e6u6drDkc9OU4uDKnhtrUpyzl_IY8Zdn32I"
    "Authorization" = "Bearer eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImRrZHpxeHJydHJjYXFreWhoeGZsIiwicm9sZSI6InNlcnZpY2Vfcm9sZSIsImlhdCI6MTc5ODYwMzQyOSwiZXhwIjoyMTE0MTc5NDI5fQ.vl65q5J_e6u6drDkc9OU4uDKnhtrUpyzl_IY8Zdn32I"
    "Content-Type" = "application/json"
}

# Primeiro, listar usuários para achar o ID
$webRequest = [System.Net.HttpWebRequest]::Create("https://dkdzqxrrtrcaqkyhhxfl.supabase.co/auth/v1/admin/users")
$webRequest.Method = "GET"
$webRequest.Headers["apikey"] = $headers["apikey"]
$webRequest.Headers["Authorization"] = $headers["Authorization"]

try {
    $response = $webRequest.GetResponse()
    $stream = $response.GetResponseStream()
    $reader = New-Object System.IO.StreamReader($stream)
    $result = $reader.ReadToEnd()
    Write-Host "Usuários:"
    Write-Host $result
    $result | Out-File "users_list.json"
} catch {
    Write-Host "Erro ao listar: $($_.Exception.Message)"
    if ($_.Exception.Response -ne $null) {
        $stream = $_.Exception.Response.GetResponseStream()
        $reader = New-Object System.IO.StreamReader($stream)
        $result = $reader.ReadToEnd()
        Write-Host "Body: $result"
    }
}