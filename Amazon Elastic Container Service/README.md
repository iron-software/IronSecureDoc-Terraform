# Deploy a container instance in Amazon ECS using the Terraform

Amazon Elastic Container Service (Amazon ECS) is a fully managed container orchestration service that helps you to more efficiently deploy, manage, and scale containerized applications.

## Prerequisites

- [AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)

## Setting Up AWS IAM Deployer User Account

To provision the infrastructure running on AWS ECS, you need an Identity and Access Management (IAM) user account.

On AWS management console navigate to IAM > Access management > select Users > then select **Create user**.

![Create user](terraform-01.png)

On **Specify user details** step, enter following values for **User name**.

- User name: `terraform`

![Specify user details](terraform-02.png)

On **Set permissions** step, attach policies directly to user including **AmazonECS_FullAccess**, **ElasticLoadBalancingFullAccess**, **AmazonEC2FullAccess**, **IAMFullAccess**, **CloudWatchLogsFullAccess** (the template creates a log group with a retention period) and, if you let the template create the license secret (option B below), **SecretsManagerReadWrite**.

![Attach policies to user](terraform-03.png)

Leave the other values as their defaults, the select **Create user**.

After user created navigate into user and create **Access key**. This will create a user access key ID and a secret access key. Copy these credentials and configure them to your installed AWS CLI as follows.

Launch your command line and run the following command:

```bash
aws configure
```

Provide your AWS IAM user details:

- AWS Access Key ID
- AWS Secret Access Key
- Default region name: For example, us-east-1
- Default output format: json

## Configuring Terraform Variables and Secrets

Before applying your Terraform configuration, it's essential to set up your variables and secrets correctly. Terraform allows you to define variables in `.tfvars` files, which can be particularly useful for managing sensitive information securely.

### Step 1: Modify Variables

First, review and modify the Terraform variables defined in your `variables.tf` file. These variables can include configurations such as the **AWS region**, **ECS cluster name**, and any other parameters relevant to your infrastructure.

- `alb_ingress_cidrs` (**required**): the IPv4 ranges allowed to call the API, for example your office or VPN range: `alb_ingress_cidrs = ["203.0.113.0/24"]`. See [Access control](#access-control).
- `aws_region`: The AWS region where your resources will be deployed. Default is `ap-southeast-1`. Change as needed to match your deployment target. The examples below use `us-east-1` ARNs; use your own region in them.
- `cluster_name`: Default `app-cluster`. It also names the load balancer, target group, log group, license secret and task execution role, so give each stack in the same account its own value (at most 28 letters, digits or hyphens).
- `image`: Default is a pinned release, `ironsoftwareofficial/ironsecuredoc:2026.5.1`. Set a newer version tag (or a digest, `image@sha256:...`) to upgrade; avoid `:latest` so every task runs the same build.
- `container_cpu`: The amount of CPU units to allocate for each container. For example, `256` for 0.25 vCPU.
- `container_memory`: The amount of memory (in MiB) to allocate for each container. For example, `512` for 512MiB.
- `container_allowed_origins`: Browser origins allowed to call the API (CORS), as a comma-separated string, for example `"https://app.example.com"`. Default is empty, which allows no browser origins and suits server-to-server use. `all` lets any web page call the API from a visitor's browser.
- `certificate_arn`: Optional ACM certificate ARN that turns on HTTPS (see [HTTPS](#https)). Default is empty (HTTP only, unencrypted).
- `service_desired_count`: The desired number of instances of your application to run. For example, `3` for high availability.

Above is recommended to change but not required.

### Step 2: Provide the license key

The license key is delivered to the container through AWS Secrets Manager (an ECS `secrets` entry), so it never appears in the task definition. Set **exactly one** of the following; Terraform refuses to plan if both or neither are set.

**Option A (recommended): use an existing secret.** Create a Secrets Manager secret whose value is the license key as a plain string, then pass its full ARN, including the random 6 character suffix Secrets Manager appends (as in the example below). The task execution role is granted access to that exact ARN only, so the template rejects a partial ARN or a bare secret name at plan time. The key never passes through Terraform and is not stored in Terraform state.

```hcl
license_key_secret_arn = "arn:aws:secretsmanager:us-east-1:123456789012:secret:ironsecuredoc-license-AbCdEf"
```

If the secret is encrypted with a customer-managed KMS key, also set `license_key_kms_key_arn` so the task execution role may decrypt it (it is granted `kms:Decrypt` on that key only):

```hcl
license_key_kms_key_arn = "arn:aws:kms:us-east-1:123456789012:key/11111111-2222-3333-4444-555555555555"
```

**Option B (shortcut): pass the key to Terraform.** Put it in a separate `secret.tfvars` file and the template creates the secret for you.

```hcl
license_key = "YOUR_LICENSE_KEY"
```

> **Warning:** with `license_key`, the key is stored in plain text in the Terraform state (as the secret version's value). Protect your state accordingly, and use `license_key_secret_arn` for production.

The task execution role's name starts with `<cluster_name>-exec-` (AWS adds a unique suffix) and it is allowed to read only the license key secret (plus the standard ECS execution permissions).

## Network layout

The template creates its own dedicated VPC and does not use or modify your default VPC.

- **VPC** with CIDR `vpc_cidr` (default `10.0.0.0/16`).
- **Public subnets** (one per availability zone): hold the load balancer and the NAT gateway(s) only.
- **Private subnets** (one per availability zone): hold the ECS tasks only. Tasks get no public IP (`assign_public_ip = false`) and cannot be reached from the internet directly.
- **NAT gateway** for outbound traffic from the tasks (image pulls, CloudWatch Logs, licensing and analytics calls).
- **Security groups**: the load balancer accepts port 80 (and 443 when `certificate_arn` is set) from `alb_ingress_cidrs`, and can send traffic only to the service on `container_port`. The service accepts only `container_port` (TCP) and only from the load balancer security group.

| Variable | Default | Description |
|---|---|---|
| `vpc_cidr` | `10.0.0.0/16` | CIDR block of the VPC, from /16 to /19. Pick a range that does not overlap your peered or VPN networks. Each subnet is 8 bits smaller than the VPC: /24 for a /16, down to /27 for a /19, the smallest a load balancer accepts. |
| `az_count` | `2` | Number of availability zones. Must be at least 2 (a load balancer needs two zones) and no more than the region has available. Zones are looked up from the region, not hard-coded. |
| `log_retention_days` | `30` | Days to keep container logs in the CloudWatch Logs group `/ecs/<cluster_name>/<task_family>`. |
| `one_nat_gateway_per_az` | `false` | `false` creates a single NAT gateway; `true` creates one per availability zone for resilience. |
| `alb_ingress_cidrs` | none (required) | IPv4 ranges allowed to reach the load balancer on port 80, and 443 when HTTPS is on. `0.0.0.0/0` is refused unless `allow_public_ingress = true`. |
| `allow_public_ingress` | `false` | Allows `0.0.0.0/0` in `alb_ingress_cidrs`. See [Access control](#access-control). |
| `load_balancer_internal` | `false` | `true` gives the load balancer private IPs only, reachable from the VPC and networks connected to it (peering, VPN, Direct Connect). |

### Access control

IronSecureDoc has no authentication of its own: anyone who can reach the load balancer can call the API and use your license. The template therefore requires `alb_ingress_cidrs` and refuses `0.0.0.0/0` by default.

- Prefer a small allow-list (your servers' egress IPs, office or VPN ranges), or `load_balancer_internal = true` when the callers are inside your AWS network.
- Set `allow_public_ingress = true` only when you put your own authentication in front of the API (for example AWS WAF rules or an API gateway), or for a short-lived test.

### NAT gateway cost

A NAT gateway costs roughly **$32 per month per gateway** (about $0.045 per hour) plus approximately $0.045 per GB of data processed, using us-east-1 prices as a reference. Prices vary by region and change over time, so check the current AWS pricing for your region. With `one_nat_gateway_per_az = true` the hourly cost is multiplied by `az_count`.

### Upgrading from the default-VPC version

Earlier versions deployed into the default VPC with public IPs. Do not apply this version on top of an existing `v1.0.0` stack. The load balancer would have to move to subnets in a different VPC while its security group and target group are replaced, and the apply is likely to fail partway through.

Upgrade instead with a clean redeploy during a maintenance window:

1. With your `v1.0.0` checkout, run `terraform destroy`. **If you ever imported an existing `ecsTaskExecutionRole`** (as the `v1.0.0` README troubleshooting section suggested), first run `terraform state rm aws_iam_role.ecsTaskExecutionRole aws_iam_role_policy_attachment.ecsTaskExecutionRole_policy`, so the destroy does not delete that shared role and break other ECS workloads in the account.
2. Check out this version, set the new license input (`license_key_secret_arn` is recommended) and `alb_ingress_cidrs`, and run `terraform apply` with an empty state. `alb_ingress_cidrs` has no default, so the apply stops until you set it. To keep the earlier public access, set `alb_ingress_cidrs = ["0.0.0.0/0"]` and `allow_public_ingress = true`, but read [Access control](#access-control) first.
3. Update clients to the new `app_url`. The load balancer's DNS name changes.

To keep the old behaviour, pin tag `v1.0.0`.

## HTTPS

> **Warning:** by default (`certificate_arn` empty) the load balancer serves plain HTTP on port 80. Uploaded PDFs, license-protected API calls and any passwords you send are transmitted in clear text. Enable HTTPS for anything other than a throwaway test, and/or restrict access with `alb_ingress_cidrs`. When HTTP is in use, Terraform prints a `transport_warning` output as a reminder.

To enable HTTPS, set one variable:

```hcl
certificate_arn = "arn:aws:acm:us-east-1:123456789012:certificate/xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx"
```

- The certificate must be an AWS Certificate Manager (ACM) certificate already issued (status `Issued`) in the **same region** as the deployment (`aws_region`; the example ARN above is in `us-east-1`). The template does not create certificates or DNS records; point your own DNS name at the `app_url` load balancer host.
- An HTTPS listener on port 443 forwards to the service using the `ELBSecurityPolicy-TLS13-1-2-2021-06` policy (TLS 1.3 with TLS 1.2 fallback).
- The port 80 listener becomes a permanent (HTTP 301) redirect to HTTPS.
- The load balancer security group also opens port 443 to `alb_ingress_cidrs`.
- `app_url` then starts with `https://`. Note that the certificate matches your own domain name, not the load balancer's default DNS name, so use your domain when calling the API.

## Running Terraform Commands

This template requires Terraform 1.9 or newer.

## Initialize Terraform

Run `terraform init` to initialize the Terraform deployment. This command prepares your working directory for other commands, downloads the AWS provider required to manage your AWS resources, and ensures you have the latest version of the provider.

```Console
terraform init -upgrade
```

## Create a Terraform execution plan

Run [terraform plan](https://www.terraform.io/docs/commands/plan.html) to create an execution plan. This step is crucial as it allows you to review what Terraform will do before making any changes to your AWS infrastructure.

```Console
terraform plan -var-file="secret.tfvars" -out main.tfplan
```

## Apply a Terraform execution plan

Run [terraform apply](https://www.terraform.io/docs/commands/apply.html) to apply the execution plan to your cloud infrastructure.

```Console
terraform apply main.tfplan
```

## Verify the results

1. **Check the Application URL**: After applying the execution plan, Terraform outputs the `app_url`. To display the `app_url` again, you can use the `terraform output` command:

    ```Console
    terraform output -raw app_url
    ```

2. **Validate the Deployment**: Use `curl` or Postman to send a request to your application to ensure it's responding correctly. The example below uses `curl` to ping your application's health check endpoint, which should return `pong` if the application is running correctly.

    ```bash
    curl <app_url>/v1/document-services/ping
    ```

    With HTTPS, call your own domain name instead of the load balancer host, for example `curl https://securedoc.example.com/v1/document-services/ping`.

## Troubleshooting

### Issue: A load balancer or target group with the same name already exists

The load balancer and target group are named `<cluster_name>-alb` and `<cluster_name>-tg`, and these names must be unique per region in your account. Set a different `cluster_name` for each stack, or set `load_balancer_name` and `target_group_name` explicitly.

### Issue: Tasks keep stopping and the deployment fails

The service has a deployment circuit breaker, so ECS stops a deployment whose tasks never become healthy instead of restarting them forever. Check the container logs in the CloudWatch Logs group `/ecs/<cluster_name>/<task_family>` and the stopped task's reason in the ECS console. A wrong license key, or a `license_key_secret_arn` the task execution role cannot read (for example a secret encrypted with a KMS key that is not set in `license_key_kms_key_arn`), are the usual causes.
