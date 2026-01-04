#!/bin/bash

# Arch Linux Base Installation Script
# For Lenovo V15 G2 (Ryzen 5 5500U, 16GB RAM, NVMe)
# Timezone: America/Lima | Locale: en_US.UTF-8

set -e

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Functions
print_header() {
    echo -e "\n${CYAN}╔════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║${NC}  ${BLUE}Arch Linux Base Installer${NC}           ${CYAN}║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════╝${NC}\n"
}

print_step() {
    echo -e "${GREEN}[✓]${NC} $1"
}

print_info() {
    echo -e "${BLUE}[i]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[!]${NC} $1"
}

print_error() {
    echo -e "${RED}[✗]${NC} $1"
}

check_uefi() {
    if [ ! -d /sys/firmware/efi/efivars ]; then
        print_error "System is not booted in UEFI mode!"
        exit 1
    fi
    print_step "UEFI mode confirmed"
}

check_internet() {
    print_info "Checking internet connection..."
    if ping -c 3 archlinux.org &>/dev/null; then
        print_step "Internet connection OK"
        return 0
    else
        print_warning "No internet connection detected"
        return 1
    fi
}

setup_wifi() {
    echo -e "\n${CYAN}═══ WiFi Setup ═══${NC}"
    read -p "Do you want to configure WiFi? (y/n): " setup_wifi
    
    if [[ $setup_wifi == "y" || $setup_wifi == "Y" ]]; then
        print_info "Available networks:"
        iwctl station wlan0 scan
        sleep 2
        iwctl station wlan0 get-networks
        
        read -p "Enter WiFi network name (SSID): " wifi_ssid
        read -sp "Enter WiFi password: " wifi_pass
        echo
        
        iwctl --passphrase "$wifi_pass" station wlan0 connect "$wifi_ssid"
        sleep 3
        
        if check_internet; then
            print_step "WiFi connected successfully"
        else
            print_error "Failed to connect to WiFi"
            exit 1
        fi
    fi
}

# Main Installation
clear
print_header

# 1. Pre-installation checks
print_info "Step 1: Pre-installation checks"
check_uefi

if ! check_internet; then
    setup_wifi
fi

# Sync time
timedatectl set-ntp true
print_step "System clock synchronized"

# 2. Disk setup
echo -e "\n${CYAN}═══ Disk Configuration ═══${NC}"
print_warning "Available disks:"
lsblk -d -o NAME,SIZE,TYPE | grep disk

DISK="/dev/nvme0n1"
print_warning "Target disk: $DISK"
read -p "Is this correct? This will ERASE ALL DATA! (yes/no): " disk_confirm

if [ "$disk_confirm" != "yes" ]; then
    print_error "Installation cancelled"
    exit 1
fi

print_info "Wiping disk..."
wipefs -af $DISK
sgdisk -Z $DISK

print_info "Creating partitions..."
parted -s $DISK mklabel gpt
parted -s $DISK mkpart primary fat32 1MiB 513MiB
parted -s $DISK set 1 esp on
parted -s $DISK mkpart primary ext4 513MiB 100%

print_step "Partitions created"

# 3. Format partitions
print_info "Formatting partitions..."
mkfs.fat -F32 ${DISK}p1
mkfs.ext4 -F ${DISK}p2
print_step "Partitions formatted"

# 4. Mount partitions
print_info "Mounting partitions..."
mount ${DISK}p2 /mnt
mkdir -p /mnt/boot/efi
mount ${DISK}p1 /mnt/boot/efi
print_step "Partitions mounted"

# 5. Install base system
echo -e "\n${CYAN}═══ Installing Base System ═══${NC}"
print_info "This may take a few minutes..."
pacstrap -K /mnt base linux linux-firmware amd-ucode vim nano networkmanager grub efibootmgr sudo
print_step "Base system installed"

# 6. Generate fstab
genfstab -U /mnt >> /mnt/etc/fstab
print_step "fstab generated"

# 7. Get user input
echo -e "\n${CYAN}═══ System Configuration ═══${NC}"
read -p "Enter hostname (computer name): " hostname
read -p "Enter username: " username
read -sp "Enter password for $username: " user_pass
echo
read -sp "Confirm password: " user_pass_confirm
echo

if [ "$user_pass" != "$user_pass_confirm" ]; then
    print_error "Passwords do not match!"
    exit 1
fi

read -sp "Enter root password: " root_pass
echo
read -sp "Confirm root password: " root_pass_confirm
echo

if [ "$root_pass" != "$root_pass_confirm" ]; then
    print_error "Passwords do not match!"
    exit 1
fi

# 8. Configure system
print_info "Configuring system..."

# Create configuration script
cat > /mnt/config_system.sh << EOF
#!/bin/bash

# Timezone
ln -sf /usr/share/zoneinfo/America/Lima /etc/localtime
hwclock --systohc

# Locale
echo "en_US.UTF-8 UTF-8" > /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf

# Keyboard
echo "KEYMAP=us" > /etc/vconsole.conf

# Hostname
echo "$hostname" > /etc/hostname

# Hosts
cat > /etc/hosts << HOSTS
127.0.0.1    localhost
::1          localhost
127.0.1.1    $hostname.localdomain $hostname
HOSTS

# Root password
echo "root:$root_pass" | chpasswd

# Create user
useradd -m -G wheel -s /bin/bash $username
echo "$username:$user_pass" | chpasswd

# Enable sudo for wheel group
echo "%wheel ALL=(ALL:ALL) ALL" >> /etc/sudoers

# Install and configure GRUB
grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=GRUB
grub-mkconfig -o /boot/grub/grub.cfg

# Enable NetworkManager
systemctl enable NetworkManager

EOF

chmod +x /mnt/config_system.sh
arch-chroot /mnt /config_system.sh
rm /mnt/config_system.sh

print_step "System configured"

# 9. Finish
echo -e "\n${GREEN}╔════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║${NC}  ${BLUE}Installation Complete!${NC}               ${GREEN}║${NC}"
echo -e "${GREEN}╚════════════════════════════════════════╝${NC}\n"

print_info "System Information:"
echo -e "  Hostname: ${CYAN}$hostname${NC}"
echo -e "  Username: ${CYAN}$username${NC}"
echo -e "  Timezone: ${CYAN}America/Lima${NC}"
echo -e "  Locale:   ${CYAN}en_US.UTF-8${NC}"

echo -e "\n${YELLOW}Next steps:${NC}"
echo "  1. umount -R /mnt"
echo "  2. reboot"
echo "  3. Remove installation media"
echo "  4. Login with your username and password"

read -p "Press Enter to unmount and prepare for reboot..."

umount -R /mnt
print_step "System unmounted. Ready to reboot!"
echo -e "\n${GREEN}Type 'reboot' when ready.${NC}\n"