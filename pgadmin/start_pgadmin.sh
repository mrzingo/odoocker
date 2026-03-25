#!/bin/bash

set -e

# Source environment variables
set -a
source /.env
set +a

# Check if PGADMIN_DEFAULT_EMAIL is set
if [[ -z $PGADMIN_DEFAULT_EMAIL ]]; then
    echo "PGADMIN_DEFAULT_EMAIL is not set. Exiting..."
    exit 1
fi

# Modify the email to replace @ with _
DIR_NAME="/var/lib/pgadmin/storage/${PGADMIN_DEFAULT_EMAIL//@/_}"

# Create the directory using the modified name
mkdir -p "$DIR_NAME"

# Generate JSON for each matching variable
DB_PATH="/var/lib/pgadmin/pgadmin4.db"
PASSFILE_PATH="/pgadmin4/pgpassfile"
passfile_content=""
json_output="{\"Servers\":{"
index=1
while true; do
    name_var="PGADMIN_DB${index}_NAME"
    if [[ -z ${!name_var} ]]; then
        break
    fi

    host_var="PGADMIN_DB${index}_HOST"
    port_var="PGADMIN_DB${index}_PORT"
    maintenance_db_var="PGADMIN_DB${index}_MAINTENANCE_DB"
    username_var="PGADMIN_DB${index}_USERNAME"
    password_var="PGADMIN_DB${index}_PASSWORD"
    tunnel_host_var="PGADMIN_DB${index}_TUNNEL_HOST"
    tunnel_port_var="PGADMIN_DB${index}_TUNNEL_PORT"
    tunnel_username_var="PGADMIN_DB${index}_TUNNEL_USERNAME"
    use_tunnel="0"
    if [[ -n ${!tunnel_host_var} ]]; then
        use_tunnel="1"
    fi

    # pgpass format: hostname:port:database:username:password
    passfile_content+="${!host_var:-localhost}:${!port_var:-5432}:${!maintenance_db_var:-${!name_var}}:${!username_var:-odoo}:${!password_var:-${DB_PASSWORD}}\n"

    json_output+="\"$index\":$(jq -n \
        --arg name "${!name_var}" \
        --arg host "${!host_var:-localhost}" \
        --arg port "${!port_var:-5432}" \
        --arg db "${!maintenance_db_var:-${!name_var}}" \
        --arg username "${!username_var:-odoo}" \
        --arg password "${!password_var:-${DB_PASSWORD}}" \
        --arg use_tunnel "$use_tunnel" \
        --arg thost "${!tunnel_host_var}" \
        --arg tport "${!tunnel_port_var:-22}" \
        --arg tuser "${!tunnel_username_var:-ubuntu}" \
        '{
            "Name": $name,
            "Group": "Servers",
            "Host": $host,
            "Port": $port|tonumber,
            "MaintenanceDB": $db,
            "Username": $username,
            "PassFile": "'"$PASSFILE_PATH"'",
            "UseSSHTunnel": $use_tunnel|tonumber,
            "TunnelHost": $thost,
            "TunnelPort": $tport,
            "TunnelUsername": $tuser,
            "TunnelAuthentication": (if ($use_tunnel|tonumber) == 1 then 1 else 0 end),
            "KerberosAuthentication": false,
            "ConnectionParameters": {
                "sslmode": "prefer",
                "connect_timeout": 10,
                "passfile": "'"$PASSFILE_PATH"'",
                "sslcert": "'"$DIR_NAME"'/.postgresql/postgresql.crt",
                "sslkey": "'"$DIR_NAME"'/.postgresql/postgresql.key"
            },
            "Shared": false
          }'),"

    index=$((index + 1))
done

# Remove trailing comma and close JSON braces
json_output=${json_output%,}
json_output+="}}"

# Save the well-formatted JSON to a file using jq
if [[ $PGADMIN_SERVERS_JSON ]]; then
    echo "$json_output" | jq '.' > "$PGADMIN_SERVERS_JSON"

    # Write credentials file used by pgAdmin when connecting imported servers
    printf "%b" "$passfile_content" > "$PASSFILE_PATH"
    chown pgadmin:root "$PASSFILE_PATH"
    chmod 600 "$PASSFILE_PATH"

    # Make the Servers.json file readable for all users
    chmod 755 "/pgadmin4/servers.json"

    echo "JSON configuration saved to $PGADMIN_SERVERS_JSON"
fi
