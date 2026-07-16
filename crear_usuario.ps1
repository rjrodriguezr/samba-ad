param (
    [Parameter(Mandatory=$false, Position=0, HelpMessage="Ruta al archivo CSV con los usuarios")]
    [string]$Path,

    [Parameter(Mandatory=$false, HelpMessage="Nombre de usuario (ej. luis.ramirez)")]
    [string]$username,

    [Parameter(Mandatory=$false, HelpMessage="Nombre a mostrar (ej. Luis Alberto Ramirez Ruiz)")]
    [string]$displayName,

    [Parameter(Mandatory=$false, HelpMessage="Primer nombre (ej. Luis)")]
    [string]$givenName,

    [Parameter(Mandatory=$false, HelpMessage="Apellidos (ej. Ramirez Ruiz)")]
    [string]$sn,

    [Parameter(Mandatory=$false, HelpMessage="Correo electronico (ej. luis.ramirez@policia.gob.pe)")]
    [string]$mail,

    [Parameter(Mandatory=$false, HelpMessage="Cargo o Rango (ej. Capitan PNP)")]
    [string]$title,

    [Parameter(Mandatory=$false, HelpMessage="Direccion operativa (ej. DIRINCRI) - Opcional")]
    [string]$unidad
)

function Create-ADUser {
    param (
        [Parameter(Mandatory=$true)]
        [string]$username,
        [Parameter(Mandatory=$true)]
        [string]$displayName,
        [Parameter(Mandatory=$true)]
        [string]$givenName,
        [Parameter(Mandatory=$true)]
        [string]$sn,
        [Parameter(Mandatory=$true)]
        [string]$mail,
        [Parameter(Mandatory=$true)]
        [string]$title,
        [Parameter(Mandatory=$false)]
        [string]$unidad
    )

    Write-Host "`n[+] Iniciando creacion del usuario: ${username} (${displayName})" -ForegroundColor Cyan

    $password = "user2026"

    # 1. Crear el usuario base con samba-tool
    $createResult = docker exec samba_active_directory samba-tool user create $username $password --mail-address=$mail 2>&1
    
    # Si el comando fallo por alguna razon que no sea que ya existe
    if ($LASTEXITCODE -ne 0 -and $createResult -notmatch "LDAP error 68 LDAP_ENTRY_ALREADY_EXISTS|already exists") {
        Write-Host "[-] Error al crear el usuario base ${username}: ${createResult}" -ForegroundColor Red
        return
    }

    # 2. Construir el LDIF de modificacion con replace: para todos los campos
    $dn = "dn: CN=${username},CN=Users,DC=policia,DC=gob,DC=pe"
    $ldifLines = @(
        $dn,
        "changetype: modify",
        "replace: displayName",
        "displayName: ${displayName}",
        "-",
        "replace: givenName",
        "givenName: ${givenName}",
        "-",
        "replace: sn",
        "sn: ${sn}",
        "-",
        "replace: mail",
        "mail: ${mail}",
        "-",
        "replace: title",
        "title: ${title}"
    )

    # Si la unidad es proporcionada, la agregamos al LDIF.
    if (-not [string]::IsNullOrWhiteSpace($unidad)) {
        $ldifLines += @(
            "-",
            "replace: department",
            "department: ${unidad}"
        )
    }

    # Unir las lineas con \n para que bash -c "echo -e '...'" las procese correctamente en el contenedor
    $ldifString = $ldifLines -join "\n"

    # Escapar comillas simples para la ejecucion de bash
    $escapedLdifString = $ldifString.Replace("'", "'\''")

    # 3. Aplicar las modificaciones con ldbmodify
    $modifyResult = docker exec samba_active_directory bash -c "echo -e '${escapedLdifString}' | ldbmodify -H /var/lib/samba/private/sam.ldb" 2>&1

    if ($LASTEXITCODE -eq 0) {
        Write-Host "[OK] Proceso terminado para ${username} con exito." -ForegroundColor Green
    } else {
        Write-Host "[-] Error al modificar atributos para ${username}: ${modifyResult}" -ForegroundColor Red
    }
}

# Flujo principal de ejecucion
if (-not [string]::IsNullOrWhiteSpace($Path)) {
    if (-not (Test-Path $Path)) {
        Write-Error "El archivo especificado no existe: $Path"
        exit 1
    }
    
    Write-Host "[*] Leyendo usuarios desde el archivo: $Path" -ForegroundColor Yellow
    # Importar CSV
    $usuarios = Import-Csv -Path $Path -Delimiter ","
    
    foreach ($u in $usuarios) {
        # Validar campos minimos obligatorios
        if ([string]::IsNullOrWhiteSpace($u.username) -or [string]::IsNullOrWhiteSpace($u.displayName) -or [string]::IsNullOrWhiteSpace($u.givenName) -or [string]::IsNullOrWhiteSpace($u.sn) -or [string]::IsNullOrWhiteSpace($u.mail) -or [string]::IsNullOrWhiteSpace($u.title)) {
            Write-Host "[-] Faltan campos obligatorios para el registro: $($u | Out-String)" -ForegroundColor Yellow
            continue
        }
        Create-ADUser -username $u.username -displayName $u.displayName -givenName $u.givenName -sn $u.sn -mail $u.mail -title $u.title -unidad $u.unidad
    }
}
elseif (-not [string]::IsNullOrWhiteSpace($username)) {
    # Validar campos individuales
    if ([string]::IsNullOrWhiteSpace($displayName) -or [string]::IsNullOrWhiteSpace($givenName) -or [string]::IsNullOrWhiteSpace($sn) -or [string]::IsNullOrWhiteSpace($mail) -or [string]::IsNullOrWhiteSpace($title)) {
        Write-Error "Para crear un unico usuario, debe especificar: -username, -displayName, -givenName, -sn, -mail, -title"
        exit 1
    }
    Create-ADUser -username $username -displayName $displayName -givenName $givenName -sn $sn -mail $mail -title $title -unidad $unidad
}
else {
    Write-Host "Uso del script:" -ForegroundColor Yellow
    Write-Host "1. Desde archivo CSV:" -ForegroundColor Gray
    Write-Host "   .\crear_usuario.ps1 -Path .\usuarios_ejemplo.csv" -ForegroundColor White
    Write-Host "2. Individual:" -ForegroundColor Gray
    Write-Host "   .\crear_usuario.ps1 -username 'luis.ramirez' -displayName 'Luis Ramirez' -givenName 'Luis' -sn 'Ramirez' -mail 'luis.ramirez@policia.gob.pe' -title 'Capitan PNP'" -ForegroundColor White
    Write-Host "`n[!] No se especifico ninguna accion. Por favor, pase -Path o los datos individuales del usuario." -ForegroundColor Red
}