# Data Layer: application connection requirements

Owner: Kareem Hamdi. For the application integration (Moaaz Ehab).

## Connection details

| Setting | Source |
|---|---|
| Host | `db_address` Terraform output (private DNS name, resolves inside the VPC) |
| Port | `db_port` Terraform output (3306) |
| Database | `db_name` Terraform output (default `appdb`) |
| Network | Only instances in the app security group can reach the database |
| Credentials | Not exported by Terraform. Delivery to the app is still to be agreed with Haitham (Security) |

## TLS is mandatory

The DB parameter group sets `require_secure_transport = 1`. Unencrypted
connections are rejected with MySQL error 3159.

The application must:

1. Connect with TLS.
2. Trust the Amazon RDS CA bundle for `us-east-1`:
   `https://truststore.pki.rds.amazonaws.com/us-east-1/us-east-1-bundle.pem`
3. Verify the server certificate and hostname, using the `db_address` host name
   (not an IP address). TLS without verification encrypts the traffic but does
   not prove which server answered.

Examples:

```bash
# MySQL client (the MariaDB client uses different options: --ssl-ca and --ssl-verify-server-cert)
mysql -h "$DB_HOST" -P 3306 -u "$DB_USER" -p \
  --ssl-mode=VERIFY_IDENTITY --ssl-ca=/path/to/us-east-1-bundle.pem appdb
```

```python
# mysql-connector-python
mysql.connector.connect(
    host=db_host, port=3306, user=db_user, password=db_password, database="appdb",
    ssl_ca="/path/to/us-east-1-bundle.pem",
    ssl_verify_cert=True, ssl_verify_identity=True,
)
```

## Points to plan for in the compute layer

- With the NAT gateway off (the default), app instances have no general internet
  access, so do not rely on downloading the CA bundle from the URL above at boot.
- The current demo app uses only the Python standard library, which has no MySQL
  driver. A driver or client has to be made available to the instances.
- `.gitignore` excludes `*.pem`, so a bundle added to the repository would need
  an agreed exception. The bundle is a public certificate, not a secret.
