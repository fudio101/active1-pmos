# Connecting to the phone

SSH aliases, keys and the first password: [`setup.md`](setup.md#3-ssh-alias-and-key-login).

## USB cable

The running phone shows up as a USB network adapter and is always at **`172.16.42.1`**. This
works before Wi-Fi is set up.

```sh
ssh your-user@172.16.42.1
```

If your computer gets no address on that adapter by itself (Linux):

```sh
ip link                                        # find the new interface
sudo ip addr add 172.16.42.2/24 dev <iface>
sudo ip link set <iface> up
```

**If the phone stops early in the boot** (for example "waiting for root partition"), the
initramfs has a telnet debug shell on the same address: `telnet 172.16.42.1`.

## Wi-Fi

NetworkManager is in the image. On the phone:

```sh
nmcli dev wifi list
sudo nmcli dev wifi connect "SSID" password "PASSWORD"
nmcli -g IP4.ADDRESS dev show wlan0
nmcli con show                       # saved networks
sudo nmcli con delete "SSID"         # forget one
```

A saved network reconnects at boot.

With the Server profile the Wi-Fi MAC address comes from the device serial number, so it stays
the same after a reinstall and a DHCP reservation keeps working. It also means that the phone
does not use random MAC addresses, neither to scan nor to connect.

## From outside your network

A VPN such as Tailscale is the simple way: add `tailscale` to `EXTRA_PACKAGES`, or
`sudo apk add tailscale` on the phone. A backup keeps its state.

## Keyboard on the phone itself

The Server profile removes the login prompt from the first console. With a USB or Bluetooth
keyboard, press Ctrl+Alt+F2 and log in there.

## Bluetooth keyboard

The Server profile installs `bluez` and starts it at boot. Without the profile:
`sudo apk add bluez && sudo systemctl enable --now bluetooth`. If the adapter is off:
`sudo rfkill unblock bluetooth`.

```
bluetoothctl
power on
agent on
default-agent
scan on                  # wait, note the keyboard's address
scan off
pair AA:BB:CC:DD:EE:FF   # if a PIN appears, type it on the keyboard, then Enter
trust AA:BB:CC:DD:EE:FF  # reconnects after a reboot
connect AA:BB:CC:DD:EE:FF
exit
```
