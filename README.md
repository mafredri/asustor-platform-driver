# asustor-platform-driver

Linux kernel platform driver for ASUSTOR NAS hardware (leds, buttons).

On many systems, ASUSTOR uses a mix of IT87 and CPU GPIOs to control leds and buttons. Adding support for more systems should be fairly trivial, but may require some reverse engineering to figure out which GPIOs are responsible for what.

**WARNING:** Changing GPIO input/outputs (as done by this module) without knowledge of their effects can be dangerous and lead to instability, corrupted data or a broken system. **Use at your own risk.**

## Dependencies

**Note:** The following dependencies from the mainline linux kernel are required, if they're not included by your distribution you may need to compile them yourself (note that some modules are only required on specific ASUSTOR models):

- `gpio-ich` (AS6)
- `hwmon-vid` (for the contained `asustor-it87` module)

### Optional

- `it87` (AS6, AS61, AS62, AS66XX, AS67XX, AS54XX, FS67XX)
  - This project includes a patched version of `it87` called `asustor-it87` which skips fan pwm sanity checks
    and supports more variants of IT86XX and the IT87XX chips than the kernels `it87` driver.
    Support for timer-based blinking of up to two LEDs (only works on some models) has also been added.
  - Also includes a patched version of `gpio-it87` called `asustor-gpio-it87`. The only change is supporting
    the IT8625E chip that is used in several newer ASUSTOR devices.
  - May require adding `acpi_enforce_resources=lax` to kernel boot arguments for full functionality
  - Temperature monitoring (`lm-sensors`)
  - Fan speed regulation via `pwm1`
    - See [`example/fancontrol`](./example/fancontrol) for an example `/etc/fancontrol` config for a AS62 system
    - `pwm1` etc should be in `/sys/devices/platform/asustor_it87.*/hwmon/hwmon*/`
  - Front panel LED brightness adjustment via `pwm3`

## Compatibility

- AS604T
- AS6104T (NOT TESTED!)
- AS6204T
- AS6602T, AS6604T (NOT TESTED!)
- AS6702T, AS6704T, AS6706T
- AS5402T, AS5404T (NOT TESTED!)
- FS6706T, FS6712X
- .. possibly more, if they're similar enough.

The following DMI system-manufacturer / system-product-name combinations are currently supported
(see `sudo dmidecode -s system-manufacturer` and `sudo dmidecode -s system-product-name`):
* "ASUSTOR Inc." / "AS-6xxT"
    - Identified by `asustor` kernel module as **"AS6xx"**
* "Insyde" / "AS61xx"
    - Identified by `asustor` kernel module as **"AS61xx"**
* "Insyde" / "GeminiLake"
    - These are the *Lockerstor* AS66xxT devices, like AS6604T
        - *maybe also others like Nimbustor AS520xT?*
    - Identified by `asustor` kernel module as **"AS66xx"**
* "Intel Corporation" / "Jasper Lake Client Platform"
    - These are the *Lockerstor Gen2* AS67xxT (AS6702T etc), *Nimbustor Gen2* AS54xxT (AS5402T etc)
      and *Flashstor* FS6706T/FS6712X devices.
    - Identified by `asustor` kernel module as:
        * **"AS6702"** for *Lockerstor Gen2* and *Nimbustor Gen2* with *two* SATA drives (AS6702T, AS5402T)
        * **"AS6704"** for *Lockerstor Gen2* and *Nimbustor Gen2* with *four* SATA drives (AS6704T, AS5404T)
        * **"AS6706"** for *Lockerstor Gen2* with *six* SATA drives (AS6706T)
        * **"FS6706"** for *Flashtor* with *six* slots for m.2 NVME SSDs (FS6706T)
        * **"FS6712"** for *Flashtor* with *twelve* slots for m.2 NVME SSDs (FS6712X)

## Features

- LEDs (front panel, disk)
  - Represented as subdirectories in `/sys/class/leds/`
    - In the subdirectories, you can set `brightness` to 0 or 1 to switch the LED off or on
      (for example `echo 1 | sudo tee blue:power/brightness`). Similarly, the `trigger` can
      also be configured, see [below](#set-triggers-for-leds).
    - Sometimes the name of an LED doesn't exactly represent its color, for example, on the
      *Flashstor FS6712X*, the `blue:lan` LED is actually purple when connected with 10GBit
      (but blue when connected with 1GBit). Also, sometimes two LEDs physically appear as one, so
      enabling both will create a third color (e.g. if both `nvme1:green` and `nvme1:red` are enabled,
      it will look orange).
  - See [asustor_main.c](asustor_main.c).
- Buttons
  - USB Copy Button
  - Power Button (AS6)
- Power (`/sys/class/leds/power:*`)
  - LCD
  - Front panel

## Installation

### Debian / Ubuntu / Proxmox (DKMS `.deb` / APT repository)

A single `asustor-platform-driver-dkms` package supports all compatible ASUSTOR NAS models (model detection happens at module load time) and uses DKMS to rebuild the modules automatically on kernel upgrades. Make sure your distribution's kernel headers package is installed (`linux-headers-amd64` on Debian, `linux-headers-generic` on Ubuntu, or `proxmox-default-headers` on Proxmox VE).

If you previously installed the driver with `sudo make dkms`, remove that manual install first with `sudo make dkms_clean`.

**Option 1: APT repository (recommended for automatic updates via `apt upgrade`)**

```sh
curl -fsSL https://mafredri.github.io/asustor-platform-driver/asustor-platform-driver.gpg \
  | sudo tee /usr/share/keyrings/asustor-platform-driver.gpg >/dev/null

sudo tee /etc/apt/sources.list.d/asustor-platform-driver.sources <<'EOF'
Types: deb
URIs: https://mafredri.github.io/asustor-platform-driver
Suites: stable
Components: main
Signed-By: /usr/share/keyrings/asustor-platform-driver.gpg
EOF

sudo apt update
sudo apt install asustor-platform-driver-dkms
```

**Option 2: Direct `.deb` download**

Download `asustor-platform-driver-dkms_<version>_all.deb` from the [Releases](https://github.com/mafredri/asustor-platform-driver/releases) page and install it:

```sh
sudo apt install ./asustor-platform-driver-dkms_<version>_all.deb
```

### From source

```
git clone https://github.com/mafredri/asustor-platform-driver
cd asustor-platform-driver
make
sudo make install
```

`sudo make uninstall` removes the modules again.

### NixOS
Include the platform drivers in your `flake.nix` as follows:
```
{
  inputs.asustor-platform-driver.url = "github:mafredri/asustor-platform-driver";
  # optional, not necessary for the module
  #inputs.asustor-platform-driver.inputs.nixpkgs.follows = "nixpkgs";

  outputs = { self, nixpkgs, asustor-platform-driver }: {
    # change `yourhostname` to your actual hostname
    nixosConfigurations.yourhostname = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        ./configuration.nix
        asustor-platform-driver.nixosModules.default
        { hardware.asustor.enable = true; }
      ];
    };
  };
}
```

## Tips

### Control blinking LEDs with `it87`

*Note:* This is probably not supported on all devices, only ones that use the IT8625E or IT8720F
chips or similar.

Switch off that annoying blinking of the green status LED:
```
echo 0 | sudo tee /sys/devices/platform/asustor_it87.*/hwmon/hwmon*/gpled1_blink
```

You can re-enable it with `echo 47 | sudo tee ...` because the status led is it87_gp**47**.
You can also make other GPIO LEDs blink by using their GP number instead of 47.
Note that this could even be done for two LEDs, as `gpled2_blink` also exists.

If you want the green status LED to be constantly on (without blinking),
the following should work, if `gpled1_blink` is still `47`:
```
echo 11 | sudo tee /sys/devices/platform/asustor_it87.*/hwmon/hwmon*/gpled1_blink_freq
```

Or, if you set `gpled1_blink` to `0` (or to another LED), you can switch on the status LED with:
```
echo 1 | sudo tee /sys/class/leds/green\:status/brightness
```

You can also configure the blinking frequency to one of 11 supported modes,
for example, set mode 3 with:
```
echo 3 | sudo tee /sys/devices/platform/asustor_it87.*/hwmon/hwmon*/gpled1_blink_freq
```
The following blinking frequency modes exist on the IT8625:
* **0** - 0.125s Off 0.125s On
* **1** - 0.5s Off 0.5s On
* **2** - 2s	Off	2s On
* **3** - 0.25s Off 0.25s On
* **4** - 1s Off 3s On
* **5** - 3s Off 1s On
* **6** - 2s Off	6s On
* **7** - 6s Off	2s On
* **8** - 0.5s Off 2s On
* **9** - 1s Off 1s On
* **10** - 4s Off 4s On
* **11** - Always On

Other chips also support blinking control, but might support fewer modes.
If blink frequency setting is supported at all, mode 11 (always on) *should* always work,
and setting the other modes won't break anything, but might have differing frequencies than
described above (and setting modes 8-10 will automatically set mode 0 instead).

*Mode 11 for "always on" should always work, at least the bit set there was listed in
all datasheets I checked (unfortunately, its function was never described in detail).*

### Set triggers for LEDs

Linux allows controlling LEDs with "triggers", which means that they will blink on specific events.
By default, the trigger is "none" (which means "always on") for most LEDs, but there are others that
you may enable (likely in a script that's run after boot), for example:
```
# make green USB LED blink on USB traffic
echo usb-host > /sys/class/leds/green\:usb/trigger
# make LAN led light up if the first network link is up:
echo r8169-0-200:00:link > /sys/class/leds/blue\:lan
```

`cat /sys/class/leds/green\:usb/trigger` will list the available triggers, with the currently used
one being marked with square brackes (e.g. `[none]  kbd-scrolllock kbd-numlock kbd-capslock ...`).

Note that currently the disk-related triggers (like `disk-activity`) do **not** work with NVME drives.
That's a general limitation of the Linux kernel that is independent of this project.
If this feature is ever implemented in the kernel, it will automatically work with this driver.

### `it87` and PWM polarity

This project includes a patched version of the `it87` module that is part of mainline kernel (`asustor-it87`). It skips PWM sanity checks for the fan because ASUSTOR firmware correctly initializes fans in active low polarity and can be used straight with `fancontrol` or similar tools.

Note that `it87` conflicts with `asustor-it87`, you may wish to add `it87` to the module blocklist or explicitly load `asustor-it87` instead.

~~You may want to use [`patches/001-ignore-pwm-polarity-it87.patch`](patches/001-ignore-pwm-polarity-it87.patch) for the `it87` kernel module if it complains about PWM polarity. In this case, it's possible to use `fix_pwm_polarity=1`, however, it may reverse the polarity which is unwanted (i.e. high is low, low is high). It works fine when left as configured by the firmware.~~

### Override detection of ASUSTOR device by `asustor` kernel module

If the `asustor` kernel module doesn't detect your device correctly, you can force it to treat your
ASUSTOR device as one of the supported devices by setting the `force_device` module parameter.

This can be done manually with `sudo modprobe asustor force_device=AS66xx`, or by creating
`/etc/modprobe.d/asustor.conf` with the following content:

```
# override device detection of the asustor kernel module
options asustor force_device=FS6712
```

Please replace "FS6712" with the device you want to try.  
See the [Compatibility](#compatibility)-section above for how the `asustor` kernel module identifies devices.
Alternatively, can use the following command to print module parameters, including the currently supported device names for `force_device`:

```console
$ sudo modinfo -p asustor
```

_**NOTE:** If you need to use the `force_device` parameter to make your device work, please open an issue
so the detection logic in the `asustor` kernel module can be fixed to properly support it._

### Misc

- `blue:power` and `red:power` can be turned on simultaneously for a pink-ish tint
- `green:status` and `red:status` can be turned on simultaneously for a orange-ish tint

## Support

If you would like additional hardware to be supported, pull requests are more than welcome. Otherwise, open a
[hardware support issue](https://github.com/mafredri/asustor-platform-driver/issues/new?template=hardware-support.yaml)
and attach the output of:

```
sudo scripts/collect-info.sh >asustor-info.md
```

Build and load the modules first if they load on your device (see [Installation](#installation)), so the output
shows what they detect. If you can, also run it once before loading them, which shows how the firmware set up the
pins. The script only reads: it lists the DMI strings, CPU, PCI devices, GPIO lines and pin configuration, disks,
sensors, LEDs and the related kernel log. It leaves out serial numbers, UUIDs, MAC addresses and the kernel command
line, but look through the file before attaching it. Installing `pciutils`, `gpiod` and `lm-sensors` (Debian and
Ubuntu package names) makes the output more complete.

## TODO

- Support variable amount of disk LEDs
- ~~Create a new led trigger driver so that we can blink disk LEDs individually, the existing `disk-activity` trigger always blinks all LEDs on activity from any disk~~
  - Pray that [[PATCH v13 0/2] Introduce block device LED trigger](https://lore.kernel.org/lkml/20221227225226.546489-1-arequipeno@gmail.com/T/#mc8758efa18e1b7ed51a50c298d881a2e91280b1f)
    by Ian Pilcher lands in the linux kernel
  - Pray that [[PATCH] nvme-pci: trigger disk activity LED](https://lore.kernel.org/lkml/4100a868-c5bd-91dd-0c45-a92fb1344b12@kernel.dk/T/)
    by Enzo Matsumiya (or an alternative implementation that lets NVME disk activity trigger LEDs) lands in the linux kernel

## DKMS

DKMS rebuilds the modules automatically when a new kernel is installed.

```
sudo make dkms
```

This installs the `asustor-platform-driver` DKMS package for the running kernel and loads the modules.
It first removes any version installed before, including the separate `asustor`, `asustor-it87` and
`asustor-gpio-it87` packages that versions before 0.3.0 installed, and unloads modules that are already
loaded so the new version runs.

With Secure Boot enabled, the kernel only loads the modules after the key DKMS signs them with is
enrolled; until then `modprobe` fails with "Key was rejected by service". See
[DKMS module signing](https://github.com/dkms-project/dkms#module-signing) for how to enroll it with `mokutil`.

To remove the package:

```
sudo make dkms_clean
```
