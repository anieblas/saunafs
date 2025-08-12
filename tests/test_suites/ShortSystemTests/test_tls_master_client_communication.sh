timeout_set "2 minutes"

# Usage: generate_certs <output_dir>
generate_certs() {
    local output_dir="$1"

    mkdir -p "$output_dir"
    cd "$output_dir"

    rm -f ca.key ca.crt ca.srl server.key server.csr server.crt client.key client.csr client.crt

    # 1. Create CA key and certificate (valid for 1 day)
    openssl genrsa -out ca.key 4096
    openssl req -x509 -new -nodes -key ca.key -sha256 -days 1 -out ca.crt -subj "/CN=Test CA"

    # 2. Create server key and CSR
    openssl genrsa -out server.key 4096
    openssl req -new -key server.key -out server.csr -subj "/CN=Test Server"

    # 3. Sign server CSR with CA
    openssl x509 -req -in server.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
        -out server.crt -days 1 -sha256

    # 4. Create client key and CSR
    openssl genrsa -out client.key 4096
    openssl req -new -key client.key -out client.csr -subj "/CN=Test Client"

    # 5. Sign client CSR with CA
    openssl x509 -req -in client.csr -CA ca.crt -CAkey ca.key -CAcreateserial \
        -out client.crt -days 1 -sha256

    echo "All certificates and keys have been regenerated in $output_dir and are valid for 1 day."
}

# Set up temp directory for certs
echo "Generating TLS certificates for master-client communication test..."
TLS_CERTS_DIR=${TEMP_DIR}/testcerts
generate_certs ${TLS_CERTS_DIR}

# Generate a second CA and client certs (invalid for master trust)
INVALID_TLS_CERTS_DIR=${TEMP_DIR}/invalid_testcerts
generate_certs ${INVALID_TLS_CERTS_DIR}

master_cfg="|TLS_CERT_FILE = ${TLS_CERTS_DIR}/server.crt"
master_cfg+="|TLS_KEY_FILE = ${TLS_CERTS_DIR}/server.key"
master_cfg+="|TLS_SERVER_CA_CERT_DIR = ${TLS_CERTS_DIR}"

USE_RAMDISK=YES \
	MOUNTS=2 \
    MOUNT_EXTRA_CONFIG="tlsenabled=1,tlscertfile=${TLS_CERTS_DIR}/client.crt,tlskeyfile=${TLS_CERTS_DIR}/client.key,tlsservercacertdir=${TLS_CERTS_DIR}" \
	MASTER_EXTRA_CONFIG="$master_cfg" \
    setup_local_empty_saunafs info

cd "${info[mount0]}"

# Create multiple files to test TLS communication
for i in {1..5}; do
    touch file_tls_$i.txt
done

# Verify that all files were created successfully
assert_equals "5" "$(ls | grep '^file_tls_' | wc -l)"

cd ..

saunafs_mount_unmount 0

# Now test that with invalid certs, client will not mount and it
# won't be able to print mount info special inode
echo "tlsenabled=1,tlscertfile=${INVALID_TLS_CERTS_DIR}/client.crt,tlskeyfile=${INVALID_TLS_CERTS_DIR}/client.key,tlsservercacertdir=${INVALID_TLS_CERTS_DIR}" >> "${info[mount0_cfg]}"

saunafs_mount_start 0 &

cd "${info[mount0]}"

assert_failure cat .saunafs_mount_info
