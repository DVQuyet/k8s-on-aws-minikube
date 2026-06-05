# K8s on AWS bằng Terraform + Minikube

Repo này dùng Terraform để dựng một hệ thống nhỏ trên AWS:

```text
Người dùng mở URL ALB
  -> ALB nhận request
  -> ALB chuyển request vào EC2
  -> EC2 chuyển request vào Kubernetes Service
  -> Kubernetes Service chuyển request vào nginx Pod
  -> Browser thấy trang "Hello from Kubernetes"
```

Điểm quan trọng: **nginx không được cài trực tiếp trên EC2**. nginx chạy trong Kubernetes.

## Lệnh chạy

Chạy từ thư mục repo:

```bash
terraform init
terraform apply
```

Nếu muốn xem trước Terraform sẽ tạo gì:

```bash
terraform plan
```

Sau khi apply xong, lấy URL ALB:

```bash
terraform output app_url
```

Mở URL đó trên browser. Nếu thấy trang "Hello from Kubernetes" và dòng "Deployed by Quyet" là thành công.

Khi demo xong, xóa toàn bộ tài nguyên:

```bash
terraform destroy
```

## Sơ đồ kiến trúc

```text
Browser
  -> ALB :80
  -> Target Group
  -> EC2 :30080
  -> minikube-web-forward.service
  -> kubectl port-forward service/web 30080:80
  -> Kubernetes Service web
  -> nginx Pods
```

Nói dễ hiểu hơn:

- ALB là cửa ngoài Internet.
- EC2 là máy chủ chạy Minikube.
- Minikube là Kubernetes nhỏ nằm trong EC2.
- nginx Pod là app thật.
- `kubectl port-forward` là cầu nối từ EC2 vào Kubernetes Service.

## Cách wire provider

Terraform provider là plugin giúp Terraform nói chuyện với một hệ thống bên ngoài.

Trong repo này, file `provider.tf` wire 2 provider:

```hcl
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }

    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "aws" {
  region = var.aws_region
}
```

### Provider `aws`

`aws` được wire vào để Terraform gọi AWS API.

Các resource như bên dưới đều dùng provider `aws`:

```hcl
resource "aws_vpc" "this" {}
resource "aws_instance" "this" {}
resource "aws_lb" "this" {}
```

Nói đơn giản: provider `aws` là thứ cho phép Terraform tạo VPC, EC2, ALB, Security Group trên tài khoản AWS của mình.

### Provider `random`

`random` được wire vào để tạo một suffix ngẫu nhiên:

```hcl
resource "random_id" "suffix" {
  byte_length = 2
}
```

Suffix này được dùng trong `main.tf`:

```hcl
locals {
  name = "${var.project_name}-${random_id.suffix.hex}"
}
```

Ví dụ tên resource sẽ thành:

```text
k8s-minikube-ae38
```

Lý do dùng `random`: tránh trùng tên ALB, Target Group, Security Group khi chạy lại nhiều lần.

Provider `random` không tạo gì trên AWS. Nó chỉ tạo giá trị ngẫu nhiên trong Terraform state, rồi giá trị đó được dùng để đặt tên resource AWS.

Tóm lại:

```text
random tạo suffix tên
aws dùng suffix đó để tạo tài nguyên AWS
```

## Các file làm gì?

### `provider.tf`

Khai báo Terraform dùng provider nào.

Repo dùng 2 provider:

```hcl
aws
random
```

`aws` dùng để tạo tài nguyên AWS như VPC, EC2, ALB.

`random` dùng để tạo suffix ngẫu nhiên cho tên resource, ví dụ:

```text
k8s-minikube-ae38
```

Nếu không có suffix random, chạy lại nhiều lần dễ bị trùng tên ALB hoặc Target Group.

### `variables.tf`

Chứa các biến có thể chỉnh:

- `aws_region`: region AWS.
- `project_name`: tiền tố tên resource.
- `instance_type`: loại EC2.
- `key_name`: key pair để SSH, có thể để rỗng.
- `ssh_cidr`: IP/CIDR được phép SSH vào EC2.

Ví dụ nếu muốn giới hạn SSH chỉ từ IP của mình:

```hcl
ssh_cidr = "203.0.113.10/32"
```

### `main.tf`

Đây là file dựng hạ tầng AWS.

Terraform tạo:

- VPC riêng.
- 2 public subnet.
- Internet Gateway.
- Route table.
- Security Group cho ALB.
- Security Group cho EC2.
- EC2 Amazon Linux 2023.
- Application Load Balancer.
- Target Group.
- Listener HTTP port `80`.

Flow phần AWS:

```text
Internet
  -> ALB port 80
  -> Target Group
  -> EC2 port 30080
```

### `user_data.sh`

Đây là script tự chạy khi EC2 vừa được tạo.

Nó biến EC2 từ một máy Linux trống thành máy chạy Kubernetes.

Các bước chính:

```text
1. Update package
2. Cài Docker
3. Cài kubectl
4. Cài Minikube
5. Start Minikube bằng Docker driver
6. Tạo ConfigMap chứa file `index.html`
7. Deploy nginx vào Kubernetes và mount `index.html` từ ConfigMap
8. Tạo Kubernetes Service web
9. Tạo systemd service để forward EC2:30080 vào Kubernetes Service
```

App được deploy bằng Kubernetes manifest trong `user_data.sh`:

```text
Deployment web
  -> image nginx:1.27
  -> replicas 2
  -> mount index.html từ ConfigMap web-content

Service web
  -> port 80
  -> type ClusterIP
```

### `outputs.tf`

In ra thông tin sau khi Terraform chạy xong.

Quan trọng nhất:

```bash
terraform output app_url
```

URL này là URL ALB để mở app trên browser.

## Vì sao chọn Terraform?

Vì Terraform giúp tạo hạ tầng bằng code.

Nếu tạo tay trên AWS Console, lần sau rất khó nhớ đã bấm gì. Với Terraform, chỉ cần:

```bash
terraform apply
```

Terraform sẽ dựng lại hạ tầng theo đúng code.

Muốn xóa sạch:

```bash
terraform destroy
```

## Vì sao chọn Minikube?

Đề bài yêu cầu chạy Kubernetes bằng Minikube hoặc kind trên EC2.

Chọn Minikube vì:

- Dễ hiểu.
- Dễ cài trên 1 EC2.
- Phù hợp lab nhỏ.
- Không cần EKS.
- Dễ debug vì mọi thứ nằm trên một máy.

Minikube chạy bằng Docker driver:

```bash
minikube start --driver=docker --force --cpus=2 --memory=1700mb
```

Nói đơn giản:

```text
EC2
  -> Docker
  -> Minikube
  -> Kubernetes
  -> nginx
```

## Vì sao chọn nginx?

nginx nhẹ, dễ chạy, và có thể serve một file HTML đơn giản.

Mục tiêu bài này không phải viết app phức tạp. Mục tiêu là chứng minh:

```text
Terraform dựng hạ tầng
EC2 chạy Kubernetes
App chạy trong Kubernetes
ALB mở được app ra Internet
```

Trong repo này, nginx serve trang custom "Hello from Kubernetes - Deployed by Quyet" để dễ chứng minh app đã chạy thành công.

## Vì sao không cài nginx trực tiếp lên EC2?

Vì đề bài yêu cầu app phải chạy trong Kubernetes.

Không làm như này:

```text
EC2 -> cài nginx trực tiếp
```

Mà làm như này:

```text
EC2 -> Minikube -> Kubernetes Deployment -> nginx Pod
```

Kiểm tra bằng:

```bash
sudo kubectl get pods -o wide
```

Nếu thấy pod `web-...` đang chạy thì app nằm trong Kubernetes.

## Vì sao cần ALB?

Nếu không dùng ALB, người dùng phải mở:

```text
http://<ec2-public-ip>:30080
```

Cách đó chạy được nhưng không đúng tinh thần đề bài.

ALB giúp:

- Người dùng mở port chuẩn HTTP `80`.
- Có Target Group.
- Có health check.
- Kiến trúc giống cloud thực tế hơn.

## Vì sao cần `kubectl port-forward`?

ALB chỉ biết gọi vào EC2. ALB không biết pod Kubernetes nằm ở đâu.

Trong repo này, ALB gọi:

```text
EC2:30080
```

Nhưng nginx nằm trong Kubernetes Service `web`.

Vì vậy cần cầu nối:

```bash
kubectl port-forward --address 0.0.0.0 service/web 30080:80
```

Nghĩa là:

```text
EC2 port 30080
  -> Kubernetes Service web port 80
  -> nginx Pod
```

Lệnh này được chạy dưới systemd service:

```text
minikube-web-forward.service
```

Nếu không có bước này, ALB dễ bị lỗi:

```text
502 Bad Gateway
Target.FailedHealthChecks
```

## Cách chạy

Chạy từ thư mục repo:

```bash
terraform init
terraform apply
```

Sau khi apply xong:

```bash
terraform output app_url
```

Mở URL đó trên browser. Nếu thấy trang "Hello from Kubernetes" là thành công.

ALB có thể cần vài phút để healthy vì EC2 phải cài Docker, tải Minikube, start cluster và deploy nginx.

## Debug khi lỗi 502

Nếu SSH được vào EC2, kiểm tra:

```bash
sudo tail -f /var/log/user-data.log
sudo kubectl get nodes
sudo kubectl get pods -o wide
sudo kubectl get svc
curl http://localhost:30080
systemctl status minikube-web-forward.service --no-pager
```

Nếu service forward lỗi:

```bash
sudo systemctl restart minikube-web-forward.service
```

## Xóa tài nguyên

Khi demo xong:

```bash
terraform destroy
```

Lệnh này xóa hạ tầng AWS do Terraform tạo để tránh tốn tiền.

## Tóm tắt ngắn nhất

```text
Terraform tạo AWS infra
EC2 tự cài Docker + Minikube + kubectl
Minikube tạo Kubernetes cluster
Kubernetes chạy nginx và serve HTML từ ConfigMap
EC2 bind port 30080 bằng kubectl port-forward
ALB forward Internet traffic vào EC2 port 30080
Browser mở app_url thấy "Hello from Kubernetes"
```
