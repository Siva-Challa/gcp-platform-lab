#!/bin/bash
# Runs as root on every boot, so no sudo needed
export DEBIAN_FRONTEND=noninteractive
apt-get update
apt-get install -y nginx
systemctl enable --now nginx
