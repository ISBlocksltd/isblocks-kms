CANAME=$1
MYCERT=$2

if [ -z "$CANAME" ] || [ -z "$MYCERT" ]; then
    echo "Usage: $0 <CANAME> <DOMAIN NAME>"
    exit 1
fi

# optional, create a directory
mkdir -p /opt/isblocks/ca/$CANAME
cd /opt/isblocks/ca/$CANAME

# generate aes encrypted private key
openssl genrsa -out $CANAME.key 4096
# create certificate, 1826 days = 5 years
openssl req -x509 -new -nodes -key $CANAME.key -sha256 -days 1826 -out $CANAME.crt -subj '/CN=Root CA/C=UK/ST=England/L=London/O=IS Blocks'
# create certificate for service

openssl req -new -nodes -out $MYCERT.csr -newkey rsa:4096 -keyout $MYCERT.key -subj "/CN=$MYCERT/C=UK/ST=England/L=London/O=IS Blocks"
# create a v3 ext file for SAN properties
cat > $MYCERT.v3.ext << EOF
authorityKeyIdentifier=keyid,issuer
basicConstraints=CA:FALSE
keyUsage = digitalSignature, nonRepudiation, keyEncipherment, dataEncipherment
subjectAltName = @alt_names
extendedKeyUsage = serverAuth,clientAuth
[alt_names]
DNS.1 = $MYCERT
EOF
openssl x509 -req -in $MYCERT.csr -CA $CANAME.crt -CAkey $CANAME.key -CAcreateserial -out $MYCERT.crt -days 730 -sha256 -extfile $MYCERT.v3.ext

touch $MYCERT.chain.crt
cat $MYCERT.crt >> $MYCERT.chain.crt
cat $CANAME.crt >> $MYCERT.chain.crt
cp $MYCERT.chain.crt tls.crt 
cp $MYCERT.key tls.key

openssl pkcs12 -export -in $MYCERT.chain.crt -inkey $MYCERT.key -passout pass:serverpwd -out $MYCERT.p12
keytool -storepass changeit -importcert -file $CANAME.crt -keystore $CANAME.jks -alias $CANAME -noprompt
keytool -importkeystore -srckeystore $CANAME.jks -srcstorepass changeit -destkeystore $CANAME.p12 -srcstoretype JKS -deststoretype PKCS12 -deststorepass changeit   
keytool -importkeystore -srckeystore $MYCERT.p12 -srcstoretype pkcs12 -srcstorepass serverpwd -destkeystore $MYCERT.jks -deststoretype jks -deststorepass serverpwd -noprompt

# Apply Kubernetes manifests with variable substitution
export MYCERT
export CANAME
echo "Applying Kubernetes manifests for $MYCERT..."
for f in /Users/rdc/eclipse-workspace/isblocks-kms/kubernetes/*.yaml; do
    envsubst < "$f" | kubectl apply -f -
done