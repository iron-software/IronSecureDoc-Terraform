# Deploy a container instance in Azure using the Terraform

Use [Terraform](https://learn.microsoft.com/en-us/azure/terraform) to deploy IronSecureDoc Docker container and make its available with a public IP address and FQDN.

## Prerequisites

- [Install and configure Terraform](https://learn.microsoft.com/en-us/azure/developer/terraform/quickstart-configure) 1.7 or later
- [Authenticate Terraform to Azure](https://learn.microsoft.com/en-us/azure/developer/terraform/authenticate-to-azure?tabs=bash)

## Modify all resource name

### Modify all resource name in `variables.tf`

- `resource_group_name`: Name of the resource group.
- `resource_group_location`: Location of the resource group. You can find the region from REGIONS.md use the second column to fill in this variable.
- `container_group_name`:  Name of the container group.
- `container_name`: Name of the container.
- `image_tag`: The version of the image to deploy, for example `2026.5.1`. It is appended to `image`. Left unset, it deploys `2026.5.1`. If you give `image` with its own tag (`repo/name:tag`) or digest (`repo/name@sha256:...`), that is used as given, and setting `image_tag` as well is an error.
- Other variables does not required to change.

### API settings in `variables.tf`

- `pdf_max_size_mb`: Maximum size of a PDF file in MB. Default is `30`.
- `request_timeout_seconds`: Request timeout in seconds. Default is `5`.
- `allowed_origins`: Comma-separated browser origins allowed to call the API (CORS), for example `"https://example.com,https://www.example.com"`. Default is `""`, which allows no browser origin and is right for server-to-server use. `"*"` or `"all"` lets any web page call the API from a visitor's browser.

### Access control

IronSecureDoc has no authentication of its own: anyone who can reach the container can call the API and use your license. Choose who can reach it with `ip_address_type`:

- `"Public"` (default): the container gets a public IP address and the DNS name `<dns_name_label>.<region>.azurecontainer.io`. A public container group cannot be limited to source IP addresses, and the API is served over plain HTTP on `port`. Use it only for evaluation, or put your own authenticating, TLS-terminating proxy in front of it.
- `"Private"`: the container is placed in `subnet_ids` and gets only a private IP address, reachable from that virtual network and networks peered with it. The subnet must be delegated to `Microsoft.ContainerInstance/containerGroups`. `dns_name_label` is not used.

```hcl
ip_address_type = "Private"
subnet_ids      = ["/subscriptions/<subscription-id>/resourceGroups/<rg>/providers/Microsoft.Network/virtualNetworks/<vnet>/subnets/<subnet>"]
```

### Upgrading from v2.0.0

- The default image is now pinned to `2026.5.1` instead of `latest`, which is the same image today.
- `allowed_origins` now defaults to `""`. If web pages call the API from the browser, set it to their origins.
- Setting `image_tag` together with an `image` that already has a tag or digest is now an error instead of being ignored.
- Terraform 1.7 or later is required.

### Create `secret.tfvars` to contains all sensitive data and fill below variables

#### Azure Container Registry

`main.tf` appends below after `dns_name_label = var.dns_name_label`:

```hcl
image_registry_credential {
  server   = var.registry_server
  username = var.registry_username
  password = var.registry_password
}
```

`variables.tf` adds:

```hcl
variable "registry_server" {
  type        = string
  sensitive   = false
  description = "The server for the container registry. Required if the image is stored in a private registry."
}

variable "registry_username" {
  type        = string
  sensitive   = true
  description = "Username for the container registry. Required if the image is stored in a private registry."  
}

variable "registry_password" {
  type        = string
  sensitive   = true
  description = "Password for the container registry. Required if the image is stored in a private registry."
}
```

`secret.tfvars` adds:

```hcl
registry_server     = "<registry-name>.azurecr.io"
registry_username   = "YOUR-REGISTRY-USERNAME"
registry_password   = "YOUR-REGISTRY-PASSWORD"
license_key         = "YOUR-LICENSE-KEY"
```

#### Docker Hub

`secret.tfvars` adds:

```hcl
license_key         = "YOUR-LICENSE-KEY"
```

## Initialize Terraform

Run terraform init to initialize the Terraform deployment. This command downloads the Azure provider required to manage your Azure resources.

```Console
terraform init -upgrade
```

## Create a Terraform execution plan

Run [terraform plan](https://www.terraform.io/docs/commands/plan.html) to create an execution plan.

```Console
terraform plan -var-file="secret.tfvars" -out main.tfplan
```

## Apply a Terraform execution plan

Run [terraform apply](https://www.terraform.io/docs/commands/apply.html) to apply the execution plan to your cloud infrastructure.

```Console
terraform apply main.tfplan
```

## Verify the results

1. When you apply the execution plan, Terraform outputs the public IP address. To display the IP address again, run terraform output.

    ```Console
    terraform output -raw container_ipv4_address
    ```

    or display the FQDN.

    ```Console
    terraform output -raw container_fqdn
    ```

2. Use Postman or curl to validate. The result should return `pong`.

    ```bash
    curl http://<container_ipv4_address>:8080/v1/document-services/ping
    ```

    or use FQDN

    ```bash
    curl http://<container_fqdn>:8080/v1/document-services/ping
    ```

## Destroy the resource

- Create a execution plan for destroy resource

```Console
terraform plan -destroy -var-file="secret.tfvars" -out main.tfplan
```

- Apply a execution destroy plan

```Console
terraform apply main.tfplan
```
