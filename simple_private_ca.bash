#!/bin/bash

set -euo pipefail

CA_DAYS=365   # 1 year
CERT_DAYS=90  # 3 months

CA_KEY_FILE=ca.key
CA_CRT_FILE=ca.crt

DOMAINS=(
k8s.example.internal
kms.example.internal
manage.example.internal
)

CERT_COUNTRY=TW
CERT_ORGANIZATION='Example CA'
CERT_COMMON_NAME="Example Private Root CA $(date +'%Y%m')"

function create_ca()
{
  if [[ -f "$CA_KEY_FILE" ]]
  then
    echo "[=] CA already exists, reusing"
    return 0
  fi

  openssl genrsa -out "$CA_KEY_FILE" 4096

  openssl req \
    -x509 -new -nodes -sha256 \
    -key "$CA_KEY_FILE" \
    -days "$CA_DAYS" \
    -subj "/C=${CERT_COUNTRY}/O=${CERT_ORGANIZATION}/CN=${CERT_COMMON_NAME}" \
    -addext "basicConstraints=critical,CA:TRUE,pathlen:0" \
    -addext "keyUsage=critical,keyCertSign,cRLSign" \
    -addext "subjectKeyIdentifier=hash" \
    -out "$CA_CRT_FILE"

  echo "[+] CA created: $CA_CRT_FILE"
}

function create_server()
{
  local domain="$1"

  if [[ -z "$domain" ]]
  then
    echo "[!] Server domain name should NOT be empty"
    return 1
  fi

  local server_key_file="${domain}.key"
  local server_key_gpg_file="${server_key_file}.gpg"
  local server_crt_file="${domain}.crt"
  local server_ext_file="${domain}.ext"
  local server_csr_file="${domain}.csr"
  local server_csr_conf_file="${server_csr_file}.cnf"

  if [[ -f "$server_key_file" || -f "$server_key_gpg_file" ]]
  then
    echo "[=] Server already exists, reusing: $domain"
    return 0
  fi

  openssl genrsa -out "$server_key_file" 2048

  cat > "$server_csr_conf_file" <<EOF
[req]
distinguished_name = dn
prompt             = no
req_extensions     = v3_req

[dn]
C  = $CERT_COUNTRY
O  = $CERT_ORGANIZATION
CN = $domain

[v3_req]
subjectAltName = @alt_names

[alt_names]
DNS.1 = $domain
EOF

  openssl req -new -key "$server_key_file" -config "$server_csr_conf_file" -out "$server_csr_file"


  cat > "$server_ext_file" <<EOF
authorityKeyIdentifier = keyid,issuer
basicConstraints       = critical,CA:FALSE
keyUsage               = critical,digitalSignature,keyEncipherment
extendedKeyUsage       = serverAuth
subjectAltName         = DNS:$domain
EOF

  openssl x509 -req -sha256 -in "$server_csr_file" \
    -CA "$CA_CRT_FILE" -CAkey "$CA_KEY_FILE" -CAcreateserial \
    -days "$CERT_DAYS" \
    -extfile "$server_ext_file" \
    -out "$server_crt_file"

  openssl verify -CAfile "$CA_CRT_FILE" "$server_crt_file"
  rm -f "$server_ext_file" "$server_csr_file" "$server_csr_conf_file"

  echo
  echo "[+] Server generated: $domain"
}

function main()
{
  create_ca

  for domain in "${DOMAINS[@]}"
  do
    create_server "$domain"
  done
}



main
