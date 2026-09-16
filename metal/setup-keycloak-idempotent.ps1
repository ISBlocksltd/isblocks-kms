$ErrorActionPreference = "Stop"

$BaseUrl = "http://localhost:8080"
$AdminUser = "admin"
$AdminPassword = "admin"

$RealmName = "isblockskms"
$ClientId = "kms"
$Username = "kms"
$UserPassword = "kms"

function Get-AdminToken {
    param (
        [string]$BaseUrl,
        [string]$AdminUser,
        [string]$AdminPassword
    )

    $tokenResponse = Invoke-RestMethod -Method Post `
        -Uri "$BaseUrl/realms/master/protocol/openid-connect/token" `
        -ContentType "application/x-www-form-urlencoded" `
        -Body @{
            client_id  = "admin-cli"
            username   = $AdminUser
            password   = $AdminPassword
            grant_type = "password"
        }

    return $tokenResponse.access_token
}

function New-Headers {
    param (
        [string]$Token
    )

    return @{
        Authorization = "Bearer $Token"
        "Content-Type" = "application/json"
    }
}

function Get-Realm {
    param (
        [string]$BaseUrl,
        [hashtable]$Headers,
        [string]$RealmName
    )

    try {
        return Invoke-RestMethod -Method Get `
            -Uri "$BaseUrl/admin/realms/$RealmName" `
            -Headers $Headers
    } catch {
        if ($_.Exception.Response.StatusCode.value__ -eq 404) {
            return $null
        }
        throw
    }
}

function Ensure-Realm {
    param (
        [string]$BaseUrl,
        [hashtable]$Headers,
        [string]$RealmName
    )

    $existingRealm = Get-Realm -BaseUrl $BaseUrl -Headers $Headers -RealmName $RealmName

    if ($null -eq $existingRealm) {
        Write-Host "Creating realm '$RealmName'..."
        $realmBody = @{
            realm   = $RealmName
            enabled = $true
        } | ConvertTo-Json

        Invoke-RestMethod -Method Post `
            -Uri "$BaseUrl/admin/realms" `
            -Headers $Headers `
            -Body $realmBody
    } else {
        Write-Host "Realm '$RealmName' already exists. Ensuring enabled..."
        $realmBody = @{
            realm   = $RealmName
            enabled = $true
        } | ConvertTo-Json

        Invoke-RestMethod -Method Put `
            -Uri "$BaseUrl/admin/realms/$RealmName" `
            -Headers $Headers `
            -Body $realmBody
    }
}

function Get-Client {
    param (
        [string]$BaseUrl,
        [hashtable]$Headers,
        [string]$RealmName,
        [string]$ClientId
    )

    $clients = Invoke-RestMethod -Method Get `
        -Uri "$BaseUrl/admin/realms/$RealmName/clients?clientId=$ClientId" `
        -Headers $Headers

    if ($clients -and $clients.Count -gt 0) {
        return $clients[0]
    }

    return $null
}

function Ensure-Client {
    param (
        [string]$BaseUrl,
        [hashtable]$Headers,
        [string]$RealmName,
        [string]$ClientId
    )

    $existingClient = Get-Client -BaseUrl $BaseUrl -Headers $Headers -RealmName $RealmName -ClientId $ClientId

    $clientPayload = @{
        clientId                  = $ClientId
        enabled                   = $true
        publicClient              = $true
        directAccessGrantsEnabled = $true
        standardFlowEnabled       = $true
        redirectUris              = @("*")
        webOrigins                = @("*")
    }

    if ($null -eq $existingClient) {
        Write-Host "Creating client '$ClientId'..."
        $body = $clientPayload | ConvertTo-Json -Depth 10

        Invoke-RestMethod -Method Post `
            -Uri "$BaseUrl/admin/realms/$RealmName/clients" `
            -Headers $Headers `
            -Body $body
    } else {
        Write-Host "Client '$ClientId' already exists. Updating settings..."

        $clientPayload.id = $existingClient.id
        $clientPayload.protocol = if ($existingClient.protocol) { $existingClient.protocol } else { "openid-connect" }
        $body = $clientPayload | ConvertTo-Json -Depth 10

        Invoke-RestMethod -Method Put `
            -Uri "$BaseUrl/admin/realms/$RealmName/clients/$($existingClient.id)" `
            -Headers $Headers `
            -Body $body
    }
}

function Get-User {
    param (
        [string]$BaseUrl,
        [hashtable]$Headers,
        [string]$RealmName,
        [string]$Username
    )

    $users = Invoke-RestMethod -Method Get `
        -Uri "$BaseUrl/admin/realms/$RealmName/users?username=$Username" `
        -Headers $Headers

    if ($users -and $users.Count -gt 0) {
        return $users[0]
    }

    return $null
}

function Ensure-User {
    param (
        [string]$BaseUrl,
        [hashtable]$Headers,
        [string]$RealmName,
        [string]$Username
    )

    $existingUser = Get-User -BaseUrl $BaseUrl -Headers $Headers -RealmName $RealmName -Username $Username

    if ($null -eq $existingUser) {
        Write-Host "Creating user '$Username'..."

        $userBody = @{
            username = $Username
            enabled  = $true
        } | ConvertTo-Json

        Invoke-RestMethod -Method Post `
            -Uri "$BaseUrl/admin/realms/$RealmName/users" `
            -Headers $Headers `
            -Body $userBody

        $existingUser = Get-User -BaseUrl $BaseUrl -Headers $Headers -RealmName $RealmName -Username $Username
    } else {
        Write-Host "User '$Username' already exists. Ensuring enabled..."

        $userBody = @{
            id       = $existingUser.id
            username = $existingUser.username
            enabled  = $true
        } | ConvertTo-Json

        Invoke-RestMethod -Method Put `
            -Uri "$BaseUrl/admin/realms/$RealmName/users/$($existingUser.id)" `
            -Headers $Headers `
            -Body $userBody
    }

    return $existingUser
}

function Set-UserPassword {
    param (
        [string]$BaseUrl,
        [hashtable]$Headers,
        [string]$RealmName,
        [string]$UserId,
        [string]$Password
    )

    Write-Host "Setting password for user id '$UserId'..."

    $passwordBody = @{
        type      = "password"
        temporary = $false
        value     = $Password
    } | ConvertTo-Json

    Invoke-RestMethod -Method Put `
        -Uri "$BaseUrl/admin/realms/$RealmName/users/$UserId/reset-password" `
        -Headers $Headers `
        -Body $passwordBody
}

Write-Host "Getting admin token..."
$token = Get-AdminToken -BaseUrl $BaseUrl -AdminUser $AdminUser -AdminPassword $AdminPassword
$headers = New-Headers -Token $token

Ensure-Realm -BaseUrl $BaseUrl -Headers $headers -RealmName $RealmName
Ensure-Client -BaseUrl $BaseUrl -Headers $headers -RealmName $RealmName -ClientId $ClientId
$user = Ensure-User -BaseUrl $BaseUrl -Headers $headers -RealmName $RealmName -Username $Username
Set-UserPassword -BaseUrl $BaseUrl -Headers $headers -RealmName $RealmName -UserId $user.id -Password $UserPassword

Write-Host ""
Write-Host "Completed successfully:"
Write-Host "  Realm:  $RealmName"
Write-Host "  Client: $ClientId"
Write-Host "  User:   $Username"