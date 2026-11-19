# Lab 02: Compute engine in the Google Cloud console

**Goal:** create a virtual machine in the Google Cloud console using the standard settings, then manage it and clean it up.

## Overview

Compute Engine is GCP's service for running virtual machines. A VM can be customised by:

- **CPU and RAM** (machine type)
- **Operating system** (boot image)
- **Boot disk**
- **Networking** (network tags, firewall rules, IPs)

It also supports automated provisioning, startup scripts, auto-healing and custom images.

**AWS equivalent:** EC2.

---

## 1. Open Compute Engine

Go to **Compute Engine → VM instances**.
![alt text](02-compute/image.png)

## 2. Name, region and zone

Give the VM a name, then choose a region and zone close to you.

![alt text](02-compute/image-1.png)
## 3. Machine type

Pick a machine family and type. The console shows the options with their vCPU, memory and monthly cost.

![alt text](02-compute/image-2.png)

## 4. Boot disk (OS and storage)

Once the machine configuration is set, choose the boot image and disk. Here I chose **Ubuntu**.

![alt text](02-compute/image-3.png)
![alt text](02-compute/image-4.png)
## 5. Networking and firewall

Configure the firewall options to allow or block traffic to the VM.

![alt text](02-compute/image-5.png)
## 6. Add the startup script

Under **Advanced options → Management → Automation**, paste the startup script. It runs as root on **every** boot, not only the first.

![alt text](02-compute/image-9.png)

## 7. Create the VM

Click **Create** and wait for the VM to finish provisioning.

![alt text](02-compute/image-6.png)


## 8. Test nginx in the browser

Open `http://<EXTERNAL_IP>` and confirm the nginx welcome page loads. This proves nginx is running and the port-80 firewall rule works.

![alt text](02-compute/image-10.png)

## 9. Manage the VM

From the **⋮ More actions** menu you can stop, suspend, reset, start and more.
![alt text](02-compute/image-7.png)
## 10. Clean up

Delete the VM from **More actions → Delete** so it stops billing.
![alt text](02-compute/image-8.png)


