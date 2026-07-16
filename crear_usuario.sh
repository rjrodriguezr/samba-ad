#!/bin/bash

# Nombre del contenedor del Active Directory
CONTAINER_NAME="samba_active_directory"

# Inicializar variables
CSV_PATH=""
USERNAME=""
DISPLAY_NAME=""
GIVEN_NAME=""
SN=""
MAIL=""
TITLE=""
UNIDAD=""

# Colores para salida de consola
CYAN='\033[0;36m'
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[0;33m'
NC='\033[0m' # Sin color

# Función para crear el usuario en Samba Active Directory
create_ad_user() {
    local username="$1"
    local displayName="$2"
    local givenName="$3"
    local sn="$4"
    local mail="$5"
    local title="$6"
    local unidad="$7"
    local password="user2026"

    echo -e "\n${CYAN}[+] Iniciando creación del usuario: ${username} (${displayName})${NC}"

    # 1. Crear el usuario base con samba-tool
    local createResult
    createResult=$(docker exec "${CONTAINER_NAME}" samba-tool user create "${username}" "${password}" --mail-address="${mail}" 2>&1)
    local exitCode=$?

    # Si el comando falló por alguna razón que no sea que ya existe
    if [ $exitCode -ne 0 ] && [[ ! "$createResult" =~ "LDAP error 68 LDAP_ENTRY_ALREADY_EXISTS" ]] && [[ ! "$createResult" =~ "already exists" ]]; then
        echo -e "${RED}[-]$NC Error al crear el usuario base ${username}: ${createResult}"
        return 1
    fi

    # 2. Construir el LDIF de modificación
    local ldif
    ldif=$(cat <<EOF
dn: CN=${username},CN=Users,DC=policia,DC=gob,DC=pe
changetype: modify
replace: displayName
displayName: ${displayName}
-
replace: givenName
givenName: ${givenName}
-
replace: sn
sn: ${sn}
-
replace: mail
mail: ${mail}
-
replace: title
title: ${title}
EOF
)

    # Si la unidad es proporcionada, la agregamos al LDIF
    if [ -n "${unidad}" ]; then
        ldif=$(cat <<EOF
${ldif}
-
replace: department
department: ${unidad}
EOF
)
    fi

    # 3. Aplicar las modificaciones con ldbmodify
    local modifyResult
    modifyResult=$(echo "$ldif" | docker exec -i "${CONTAINER_NAME}" ldbmodify -H /var/lib/samba/private/sam.ldb 2>&1)
    local modifyExitCode=$?

    if [ $modifyExitCode -eq 0 ]; then
        echo -e "${GREEN}[OK] Proceso terminado para ${username} con éxito.${NC}"
    else
        echo -e "${RED}[-] Error al modificar atributos para ${username}: ${modifyResult}${NC}"
    fi
}

# Parsear parámetros de la línea de comandos
while [[ "$#" -gt 0 ]]; do
    case $1 in
        -p|--path) CSV_PATH="$2"; shift ;;
        -u|--username) USERNAME="$2"; shift ;;
        -d|--displayname) DISPLAY_NAME="$2"; shift ;;
        -g|--givenname) GIVEN_NAME="$2"; shift ;;
        -s|--sn) SN="$2"; shift ;;
        -m|--mail) MAIL="$2"; shift ;;
        -t|--title) TITLE="$2"; shift ;;
        -o|--unidad) UNIDAD="$2"; shift ;;
        *) echo -e "${RED}[-] Parámetro desconocido: $1${NC}"; exit 1 ;;
    esac
    shift
done

# Flujo principal de ejecución
if [ -n "$CSV_PATH" ]; then
    if [ ! -f "$CSV_PATH" ]; then
        echo -e "${RED}[-] El archivo especificado no existe: $CSV_PATH${NC}"
        exit 1
    fi

    echo -e "${YELLOW}[*] Leyendo usuarios desde el archivo: $CSV_PATH${NC}"
    
    # Procesar archivo CSV
    # Saltamos la cabecera (primera línea) y limpiamos retornos de carro (\r) de Windows
    tail -n +2 "$CSV_PATH" | tr -d '\r' | while IFS=',' read -r username displayName givenName sn mail title unidad || [ -n "$username" ]; do
        # Validar campos mínimos obligatorios
        if [ -z "$username" ] || [ -z "$displayName" ] || [ -z "$givenName" ] || [ -z "$sn" ] || [ -z "$mail" ] || [ -z "$title" ]; then
            # Si es una línea vacía en el archivo, simplemente omitirla
            if [ -z "$username$displayName$givenName$sn$mail$title" ]; then
                continue
            fi
            echo -e "${YELLOW}[-] Faltan campos obligatorios para el registro: username='$username', displayName='$displayName'${NC}"
            continue
        fi

        create_ad_user "$username" "$displayName" "$givenName" "$sn" "$mail" "$title" "$unidad"
    done

elif [ -n "$USERNAME" ]; then
    # Validar campos individuales obligatorios
    if [ -z "$DISPLAY_NAME" ] || [ -z "$GIVEN_NAME" ] || [ -z "$SN" ] || [ -z "$MAIL" ] || [ -z "$TITLE" ]; then
        echo -e "${RED}[-] Error: Para crear un único usuario, debes especificar: -u, -d, -g, -s, -m, -t${NC}"
        exit 1
    fi
    create_ad_user "$USERNAME" "$DISPLAY_NAME" "$GIVEN_NAME" "$SN" "$MAIL" "$TITLE" "$UNIDAD"

else
    # Mostrar instrucciones de uso si no se proveen parámetros correctos
    echo -e "${YELLOW}Uso del script:${NC}"
    echo -e "  1. Crear desde archivo CSV:"
    echo -e "     ./crear_usuario.sh -p ./usuarios_ejemplo.csv"
    echo -e "     ./crear_usuario.sh --path ./usuarios_ejemplo.csv"
    echo -e "  2. Crear usuario individual:"
    echo -e "     ./crear_usuario.sh -u 'luis.ramirez' -d 'Luis Ramirez' -g 'Luis' -s 'Ramirez' -m 'luis.ramirez@policia.gob.pe' -t 'Capitan PNP'"
    echo -e "\n${RED}[!] No se especificó ninguna acción. Por favor, pasa el parámetro -p/--path o los datos del usuario.${NC}"
    exit 1
fi
