provider "azurerm" {
  features {}
  subscription_id = "f5fd7d49-e6ea-41a0-b5f5-85e04e025882"
}

##############################
# 1. Resource Group
##############################

resource "azurerm_resource_group" "rg" {
  name     = "provisioner-demo-rg"
  location = "East US"
}

##############################
# 2. Networking
##############################

resource "azurerm_virtual_network" "vnet" {
  name                = "demo-vnet"
  address_space       = ["10.0.0.0/16"]
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
}

resource "azurerm_subnet" "subnet" {
  name                 = "demo-subnet"
  resource_group_name  = azurerm_resource_group.rg.name
  virtual_network_name = azurerm_virtual_network.vnet.name
  address_prefixes     = ["10.0.1.0/24"]
}

resource "azurerm_public_ip" "public_ip" {
  name                = "demo-public-ip"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name
  allocation_method   = "Static"
  sku                 = "Standard"
}

resource "azurerm_network_interface" "nic" {
  name                = "demo-nic"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  ip_configuration {
    name                          = "internal"
    subnet_id                     = azurerm_subnet.subnet.id
    private_ip_address_allocation = "Dynamic"
    public_ip_address_id          = azurerm_public_ip.public_ip.id
  }
}

##############################
# 3. NSG + SSH Rule
##############################

resource "azurerm_network_security_group" "nsg" {
  name                = "demo-nsg"
  location            = azurerm_resource_group.rg.location
  resource_group_name = azurerm_resource_group.rg.name

  security_rule {
    name                       = "Allow-SSH"
    priority                   = 1001
    direction                  = "Inbound"
    access                     = "Allow"
    protocol                   = "Tcp"
    source_port_range          = "*"
    destination_port_range     = "22"
    source_address_prefix      = "*"
    destination_address_prefix = "*"
  }
}

resource "azurerm_network_interface_security_group_association" "nsg_assoc" {
  network_interface_id      = azurerm_network_interface.nic.id
  network_security_group_id = azurerm_network_security_group.nsg.id
}

##############################
# 4. VM with Provisioners
##############################

resource "azurerm_linux_virtual_machine" "vm" {
  name                = "demo-vm"
  resource_group_name = azurerm_resource_group.rg.name
  location            = azurerm_resource_group.rg.location
  size                = "Standard_B1s"
  admin_username      = "azureuser"
  admin_password      = "P@ssword1234!"
  disable_password_authentication = false
  network_interface_ids = [azurerm_network_interface.nic.id]

  os_disk {
    caching              = "ReadWrite"
    storage_account_type = "Standard_LRS"
  }

  source_image_reference {
    publisher = "Canonical"
    offer     = "0001-com-ubuntu-server-focal"
    sku       = "20_04-lts"
    version   = "latest"
  }

  # Provisioner: local-exec
  provisioner "local-exec" {
    command = "echo VM ${self.name} created with IP ${self.public_ip_address} >> created_vms.txt"
  }

  # Provisioner: file
  provisioner "file" {
    source      = "local_script.sh"
    destination = "/home/azureuser/setup.sh"

    connection {
      type     = "ssh"
      user     = "azureuser"
      password = "P@ssword1234!"
      host     = self.public_ip_address
      timeout  = "5m"
    }
  }

  # Provisioner: remote-exec
  provisioner "remote-exec" {
    inline = [
      "chmod +x /home/azureuser/setup.sh",
      "sudo /home/azureuser/setup.sh",
      "sudo apt-get update -y",
      "sudo apt-get install -y nginx"
    ]

    connection {
      type     = "ssh"
      user     = "azureuser"
      password = "P@ssword1234!"
      host     = self.public_ip_address
      timeout  = "5m"
    }
  }

  depends_on = [
    azurerm_network_interface_security_group_association.nsg_assoc
  ]
}

##############################
# 5. Output
##############################

output "vm_public_ip" {
  value = azurerm_public_ip.public_ip.ip_address
}
