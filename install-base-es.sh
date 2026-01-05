#!/bin/bash

# Script de Instalación Base de Arch Linux
# Para Lenovo V15 G2 (Ryzen 5 5500U, 16GB RAM, NVMe)
# Zona horaria: America/Lima | Locale: en_US.UTF-8

set -e

# Colores
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # Sin color

# Funciones
print_header() {
    echo -e "\n${CYAN}╔════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║${NC}  ${BLUE}Instalador Base de Arch Linux${NC}       ${CYAN}║${NC}"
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
        print_error "¡El sistema NO está iniciado en modo UEFI!"
        exit 1
    fi
    print_step "Modo UEFI confirmado"
}

check_internet() {
    print_info "Verificando conexión a internet..."
    if ping -c 3 archlinux.org &>/dev/null; then
        print_step "Conexión a internet OK"
        return 0
    else
        print_warning "No se detectó conexión a internet"
        return 1
    fi
}

setup_wifi() {
    echo -e "\n${CYAN}═══ Configuración WiFi ═══${NC}"
    read -p "¿Deseas configurar WiFi? (y/n): " setup_wifi
    
    if [[ $setup_wifi == "y" || $setup_wifi == "Y" ]]; then
        print_info "Redes disponibles:"
        iwctl station wlan0 scan
        sleep 2
        iwctl station wlan0 get-networks
        
        read -p "Ingresa el nombre de la red WiFi (SSID): " wifi_ssid
        read -sp "Ingresa la contraseña WiFi: " wifi_pass
        echo
        
        iwctl --passphrase "$wifi_pass" station wlan0 connect "$wifi_ssid"
        sleep 3
        
        if check_internet; then
            print_step "WiFi conectado correctamente"
        else
            print_error "Error al conectar a la red WiFi"
            exit 1
        fi
    fi
}

# Instalación principal
clear
print_header

# 1. Comprobaciones previas
print_info "Paso 1: Comprobaciones previas a la instalación"
check_uefi

if ! check_internet; then
    setup_wifi
fi

# Sincronizar hora
timedatectl set-ntp true
print_step "Reloj del sistema sincronizado"

# 2. Configuración del disco
echo -e "\n${CYAN}═══ Configuración del Disco ═══${NC}"
print_warning "Discos disponibles:"
lsblk -d -o NAME,SIZE,TYPE | grep disk

DISK="/dev/nvme0n1"
print_warning "Disco objetivo: $DISK"
read -p "¿Es correcto? ¡ESTO BORRARÁ TODOS LOS DATOS! (yes/no): " disk_confirm

if [ "$disk_confirm" != "yes" ]; then
    print_error "Instalación cancelada"
    exit 1
fi

print_info "Borrando disco..."
wipefs -af $DISK
sgdisk -Z $DISK

print_info "Creando particiones..."
parted -s $DISK mklabel gpt
parted -s $DISK mkpart primary fat32 1MiB 1GiB
parted -s $DISK set 1 esp on
parted -s $DISK mkpart primary ext4 1GiB 100%

print_step "Particiones creadas"

# 3. Formatear particiones
print_info "Formateando particiones..."
mkfs.fat -F32 ${DISK}p1
mkfs.ext4 -F ${DISK}p2
print_step "Particiones formateadas"

# 4. Montar particiones
print_info "Montando particiones..."
mount ${DISK}p2 /mnt
mkdir -p /mnt/boot/efi
mount ${DISK}p1 /mnt/boot/efi
print_step "Particiones montadas"

# 5. Instalar sistema base
echo -e "\n${CYAN}═══ Instalando Sistema Base ═══${NC}"
print_info "Esto puede tardar unos minutos..."
pacstrap -K /mnt base linux linux-firmware amd-ucode vim nano networkmanager grub efibootmgr sudo zsh
print_step "Sistema base instalado"

# 6. Generar fstab
genfstab -U /mnt >> /mnt/etc/fstab
print_step "fstab generado"

# 7. Datos del usuario
echo -e "\n${CYAN}═══ Configuración del Sistema ═══${NC}"
read -p "Ingresa el hostname (nombre del equipo): " hostname
read -p "Ingresa el nombre de usuario: " username
read -sp "Ingresa la contraseña para $username: " user_pass
echo
read -sp "Confirma la contraseña: " user_pass_confirm
echo

if [ "$user_pass" != "$user_pass_confirm" ]; then
    print_error "¡Las contraseñas no coinciden!"
    exit 1
fi

read -sp "Ingresa la contraseña de root: " root_pass
echo
read -sp "Confirma la contraseña de root: " root_pass_confirm
echo

if [ "$root_pass" != "$root_pass_confirm" ]; then
    print_error "¡Las contraseñas no coinciden!"
    exit 1
fi

# 8. Configurar el sistema
print_info "Configurando el sistema..."

cat > /mnt/config_system.sh << EOF
#!/bin/bash

# Zona horaria
ln -sf /usr/share/zoneinfo/America/Lima /etc/localtime
hwclock --systohc

# Locale
echo "en_US.UTF-8 UTF-8" > /etc/locale.gen
locale-gen
echo "LANG=en_US.UTF-8" > /etc/locale.conf

# Teclado
echo "KEYMAP=us" > /etc/vconsole.conf

# Hostname
echo "$hostname" > /etc/hostname

# Hosts
cat > /etc/hosts << HOSTS
127.0.0.1    localhost
::1          localhost
127.0.1.1    $hostname.localdomain $hostname
HOSTS

# Contraseña root
echo "root:$root_pass" | chpasswd

# Crear usuario
useradd -m -G wheel -s /bin/bash $username
echo "$username:$user_pass" | chpasswd

# Habilitar sudo para wheel
echo "%wheel ALL=(ALL:ALL) ALL" >> /etc/sudoers

# Instalar GRUB
grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=Archlinux
grub-mkconfig -o /boot/grub/grub.cfg

# Habilitar red
systemctl enable NetworkManager
EOF

chmod +x /mnt/config_system.sh
arch-chroot /mnt /config_system.sh
rm /mnt/config_system.sh

print_step "Sistema configurado correctamente"

# 9. Finalizar
echo -e "\n${GREEN}╔════════════════════════════════════════╗${NC}"
echo -e "${GREEN}║${NC}  ${BLUE}¡Instalación Completada!${NC}            ${GREEN}║${NC}"
echo -e "${GREEN}╚════════════════════════════════════════╝${NC}\n"

print_info "Información del sistema:"
echo -e "  Hostname: ${CYAN}$hostname${NC}"
echo -e "  Usuario:  ${CYAN}$username${NC}"
echo -e "  Zona horaria: ${CYAN}America/Lima${NC}"
echo -e "  Locale:   ${CYAN}en_US.UTF-8${NC}"

echo -e "\n${YELLOW}Próximos pasos:${NC}"
echo "  1. umount -R /mnt"
echo "  2. reboot"
echo "  3. Retira el medio de instalación"
echo "  4. Inicia sesión con tu usuario"

read -p "Presiona Enter para desmontar y prepararte para reiniciar..."

umount -R /mnt
print_step "Sistema desmontado. ¡Listo para reiniciar!"
echo -e "\n${GREEN}Escribe 'reboot' cuando estés listo.${NC}\n"
