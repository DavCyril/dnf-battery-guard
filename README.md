# dnf-battery-guard

Stops package transactions from starting when a laptop is running on battery
with too little charge, so a power loss can't cut an RPM transaction in half.

An interrupted transaction can leave old and new package versions both
registered on the system, which causes hard-to-trace breakage later. This
guard checks the battery before any packages are changed and refuses to
continue if it's too risky.

Built for Fedora 43 with dnf5. The check reads the kernel's battery state
directly and takes about 1.5 ms. It runs only right before a real
transaction, so commands like `dnf search` or `dnf info` are unaffected.

## When an update is allowed

| Situation                                   | Result  |
|---------------------------------------------|---------|
| No system battery (desktop, VM)             | allowed |
| Charger connected (`Mains` or `USB`)        | allowed |
| Battery status `Charging` or `Full`         | allowed |
| On battery, charge at or above the minimum  | allowed |
| On battery, charge below the minimum        | blocked |

The default minimum is 50%. Peripheral batteries (mice, headsets) are
ignored.

A blocked `dnf` run stops before RPM starts. dnf adds its own prefix to the
message:

```
Running transaction
File "/etc/dnf/libdnf5-plugins/actions.d/battery-guard.actions" on line 4: Action calls for stop: ERR: LOW BATTERY 20% - plug in or charge to 50%
```

## How it works

One check script, `dnf-battery-guard`, is called from three places, one for
each way packages can reach the system:

1. **`dnf` in a terminal**: a `pre_transaction` hook for the libdnf5
   `actions` plugin. The script prints `stop=<message>` and dnf aborts.
   `raise_error=1` makes dnf stop if the script itself fails.
   `enabled=host-only` skips `--installroot` work such as mock or image
   builds, which doesn't touch the running system.
2. **GNOME Software (PackageKit)**: on Fedora, PackageKit uses the older
   libdnf and never loads libdnf5 plugins, so a polkit rule covers it. When
   the battery is low, PackageKit's install, remove, update and
   "Restart & Update" requests are denied.
3. **The offline-update reboot**: a systemd drop-in for
   `packagekit-offline-update.service` checks again at boot. This covers
   scheduling an update while plugged in, then unplugging before the reboot.
   On low battery the update is postponed: the script removes the
   `/system-update` trigger and exits with an error, and the service's
   `FailureAction=reboot` restarts into a normal session. The downloaded
   update stays on disk.

`report.html` has diagrams, an interactive simulator of the check, the
design review and the test results. Download it and open it in a browser.

## Install

Needs root. The installer adds `libdnf5-plugin-actions` if it's missing.

```sh
git clone https://github.com/DavCyril/dnf-battery-guard.git
cd dnf-battery-guard
sudo ./install.sh
```

To uninstall:

```sh
sudo ./install.sh -u
```

Installed files:

| File in repo                            | Installed to |
|-----------------------------------------|--------------|
| `dnf-battery-guard`                     | `/usr/local/sbin/dnf-battery-guard` |
| `dnf-battery-guard-offline`             | `/usr/local/sbin/dnf-battery-guard-offline` |
| `battery-guard.actions`                 | `/etc/dnf/libdnf5-plugins/actions.d/battery-guard.actions` |
| `10-dnf-battery-guard.rules`            | `/etc/polkit-1/rules.d/10-dnf-battery-guard.rules` |
| `packagekit-offline-battery-guard.conf` | `/etc/systemd/system/packagekit-offline-update.service.d/battery-guard.conf` |

## Configure

Set the minimum charge in `/usr/local/sbin/dnf-battery-guard`:

```sh
MIN_CAPACITY=50   # percent required when running on battery
```

To skip the check once from a terminal:

```sh
sudo dnf --disableplugin=actions upgrade
```

## Test it

Unplug the charger, then set `MIN_CAPACITY=101` so the battery always
counts as too low. Then run:

```sh
sudo dnf reinstall -y <any-installed-package>     # should stop with ERR: LOW BATTERY
pkcheck --action-id org.freedesktop.packagekit.package-install --process $$
                                                  # should print "not authorized"
```

Set `MIN_CAPACITY` back afterwards.

With SELinux enforcing, the polkit rule needs polkitd to run the script and
read `/sys`. The default Fedora 43 policy allows both. To confirm nothing was
denied:

```sh
sudo ausearch -m avc -ts recent | grep polkit     # should print nothing
```

## Limitations

- The battery is checked once, at the start. A very long upgrade on a weak
  battery can still run out partway. The 50% minimum is a safety margin,
  not a guarantee.
- It can't prevent interruptions you cause yourself (Ctrl-C, closing the
  terminal). To clean up after one, run `sudo dnf remove --duplicates`.
- `rpm -i` / `rpm -U` run directly bypass all three checks.
- If `libdnf5-plugin-actions` is removed, the `dnf` check disappears without
  warning. If the script is removed but the hook stays, every dnf
  transaction fails. Uninstall with `install.sh -u`, which removes both.
- If the battery files exist but can't be read, the check lets the update
  through.
- `dnf offline` / `dnf system-upgrade` reboots rely on the `dnf` hook
  alone. They have no boot-time check of their own.
- Not yet tested on real hardware: a "Restart & Update" postponed at boot,
  and whether the terminal shows the message in red or prints the colour
  codes as text. The transaction is blocked either way.
