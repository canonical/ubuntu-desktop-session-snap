# Ubuntu Desktop Session snap for Ubuntu Core Desktop

Provides a strictly confined desktop session for Ubuntu Core Desktop

## GNOME content interface

The snap uses the stock `core26` base. GNOME binaries, libraries,
typelibs, schemas, data files, and D-Bus service files are supplied by
the `gnome-desktop-runtime` snap, mounted at `$SNAP/gnome`. The session
environment and `run.sh` resolve executable and runtime paths through
that mount; host service activation continues to enter through the
session snap's declared apps.

`gdk-pixbuf-env.sh` builds revision-specific image-loader data in
`SNAP_USER_COMMON`. Glycin starts loaders with a sanitized environment,
so generated wrappers restore the session's content-library path before
executing the provider's loader binaries.

The GNOME Shell screencast service is launched from GJS modules stored in
a GResource bundle. `screencast-env.sh` extracts those modules into
`SNAP_USER_COMMON` because the bundled launcher expects a filesystem
`main.js`.

The GNOME portal backend connects to the session's restricted Shell
screenshot D-Bus interface so portal screenshot requests can be served.
GNOME Shell has a path-scoped `personal-files` plug for creating screenshot
images in the user's Pictures directory. The backend waits for Mutter's
Wayland service channel before starting so it does not initialize in a
settings-only mode during session startup.

The portal frontend pins `XDG_CURRENT_DESKTOP=ubuntu:GNOME` in its app
environment. It picks one implementation per interface by matching each
`.portal` file's `UseIn=` against that value; a client can D-Bus activate
the frontend before the host session wrapper has published `ubuntu:GNOME`
to the user manager, and a pre-session value without `gnome` would make it
fall back to `gtk.portal` (which has no GlobalShortcuts) for the life of
the process.

The GNOME portal backend connects to Mutter's ScreenCast D-Bus interface to
create PipeWire-backed screen-capture sessions. The Mutter ScreenCast slot is
provided by GNOME Shell and connected to the backend's client plug at image
seed time. The separate Shell screencast service remains available for its
GJS-based recording API.

GNOME Shell, the portal frontend and backend, and the Shell screencast
service connect to the `pipewire` provider snap through the `pipewire`
interface and set `PIPEWIRE_RUNTIME_DIR=/run/user/$SNAP_UID` to reach its
sockets in the host runtime directory. The session snap exposes the content
snap's PipeWire and SPA modules through layouts so the confined clients can
load the required plugins.

The GNOME Terminal server has the `home` plug for normal user files and a
narrow `personal-files` permission for Bash startup files and history,
allowing interactive shells to access their working directory, load the
user's Bash configuration, and persist command history. It also carries the
`toolbox` plug (connected to `distrobox:toolbox` by the image gadget), which
lets the GNOME Terminal default profile run `/snap/distrobox/current/bin/toolbox-shell`
in the ubuntu container. Explicit commands such as
`gnome-terminal -- /usr/bin/admin-console` still run on the host.

The host shell is a hidden escape hatch called **Ubuntu Core Shell**:
the session snap ships `admin-console` and its `admin-console.desktop`
entry under `$SNAP` with `NoDisplay=true`, a distinct icon, and a layout
exposing the script at `/usr/bin/admin-console` (the layout grants the
path in the app profiles). `gnome-terminal-server` has the `ssh-keys`
plug so the script can execute `/usr/bin/ssh` and read its configuration
and keys. `seed-core-shell-keybinding.sh`, started for the normal user
session, installs a one-shot custom media-keys binding
(`Ctrl+Alt+Shift+T`) that runs the stable
`/snap/$SNAP_INSTANCE_NAME/current/core-shell` launcher; existing custom
bindings are preserved and a later user change is not overwritten.
`admin-console` forwards arguments to SSH and prints its identity/warning
only for an interactive shell (no arguments, tty stdin and stdout);
non-interactive commands and piped input print no reminder. The desktop
entry has a distinct icon that Gtk.IconTheme resolves, but GNOME Terminal's
single server app ID means GNOME Shell still groups the running window
under Terminal's dock icon on Wayland; `--class`/`StartupWMClass` do not
change the Wayland app ID.

The session publishes an IBus address in `~/.config/ibus/bus/` and a
socket in `~/.cache/ibus/` for classic-compatible clients. Each daemon
start uses a new socket name so stale sockets cannot block a later boot.

## Printing

The Settings Printers panel (`gnome-control-center`),
`gsd-print-notifications`, and both portal backends
(`xdg-desktop-portal-gnome` and `xdg-desktop-portal-gtk`, which implement
`org.freedesktop.impl.portal.Print` with the GTK print dialog) use
`cups-control` to reach cupsd and `avahi-observe` for Avahi's D-Bus peer
checks. The portal frontend (`xdg-desktop-portal`) only routes portal
calls over D-Bus to the selected backend, so it needs neither plug. The
panel gets its test page renderer through a layout bind and sets
`CUPS_DATADIR` to the content snap's `usr/share/cups` so it finds
`data/testprint`. It also uses the `packagekit-session` dbus plug to
call snap-store's `org.freedesktop.PackageKit` session service when
installing printer drivers; the gadget connects it to snap-store's
slot.

The panel's printer add path calls `org.fedoraproject.Config.Printing`
on the session bus. The `system-config-printer` app provides that
service: `run-scp-dbus-service.sh` sets `PYTHONPATH` to the content
snap's Python stdlib and `dist-packages`, sets `CUPSHELPERS_XMLDIR` to
the content snap's `etc/cupshelpers` for `preferreddrivers.xml`, and
runs `scp-dbus-service.py` headlessly. The base snap ships the D-Bus
service file pointing at
`/snap/bin/ubuntu-desktop-session.system-config-printer`.

## Session environment broker

`gnome-session-service` forwards Mutter's `Setenv` updates through the
`session-environment-broker` D-Bus API. Only that app is authorized to call
the API; the broker is the only session-snap app with the
`systemd-user-environment` plug. It accepts a fixed display/session/locale
allowlist, forces `XDG_RUNTIME_DIR` and `XAUTHORITY` to host-visible paths,
and updates both user systemd and D-Bus activation environments. It
authenticates the D-Bus sender's kernel-reported AppArmor label and UID,
so other apps in the session snap cannot use the API even though they
share limited intra-snap D-Bus access. Since systemd 259 does not expose
environment reads on its user D-Bus API, the broker clears its own
`SNAP_*` variables on each update; the unconfined session wrapper removes
stale names from both environments before startup.
The D-Bus activation API has no unset operation, so removed names are
written with empty values there. Because D-Bus activation updates also
seed the systemd manager on this image, the broker applies the explicit
systemd update last to unset removed names. The existing wrapper pre-seed
and Xauthority-copy behavior remain in place.

The GNOME Session bulk exports are intentionally no-ops for the shared
environment in the patched `gnome-session-service`: the unconfined
session wrapper seeds host values before startup, while compositor
changes use the broker. Empty Setenv values are forwarded as unsets.
The GTK portal backend is registered as a D-Bus-activated user service
so the portal frontend can start it when requested.
The separate confined bootstrap process still has legacy direct-write
attempts, which AppArmor denies; it cannot mutate either shared
environment. The session's child environment remains unchanged.

The `systemd-user-control` interface retains unit control and inspection
rules for the session. It no longer grants `UpdateActivationEnvironment`,
`SetEnvironment`, `UnsetEnvironment`, or `UnsetAndSetEnvironment`; those
shared-environment writes are isolated in `systemd-user-environment`.
The source audit of GNOME Session 50.0 found that only the
`ubuntu-desktop-session` leader/init-worker calls systemd Manager methods:
`GetUnit`, `StartUnit`, and `ResetFailed`, plus unit `Properties.Get` /
`GetAll` and `PropertiesChanged`. Snapd emits those rules only in that app's
profile. The `gnome-session-service` app uses only the broker API for
environment updates. Other session apps retain the shared interface for its
existing session AppArmor rules, but receive neither systemd Manager methods
nor shared-environment write permission.

## Myna dictation HUD extension

The session ships the `myna-shell@canonical.com` GNOME Shell extension,
built from source at a pinned commit of canonical/myna (the `myna-shell`
part in `snap/snapcraft.yaml`). Myna's dictation HUD is a GTK window:
without a shell host it takes focus, and the daemon suppresses the
transcript while the HUD is focused. Mutter has no wlr-layer-shell, so
the HUD is adopted by the shell as a focus-safe overlay instead.

The extension is installed in
`$SNAP/usr/share/gnome-shell/extensions/myna-shell@canonical.com`, which
is on the shell's `XDG_DATA_DIRS` (`$SNAP/usr/share`). Installing it is
not enough: GNOME Shell only loads a non-session-mode extension whose
uuid is in `org.gnome.shell enabled-extensions`, and the Ubuntu session
mode in the content snap (`modes/ubuntu.json`) cannot be extended from
here because the shell reads it from the read-only content mount.
`seed-myna-shell-extension.sh`, started detached by `run-gnome-shell.sh`
for `--mode=ubuntu` at login, merges the uuid into that key in the
session's own dconf store (the snap-private one; the host's
`~/.config/dconf` is a different store) - the shell watches the key, so
the extension loads when the seed lands. The seed is one-shot per user:
an explicit "off" in the Extensions app, or an entry in
`org.gnome.shell disabled-extensions`, is left alone.

The extension talks to the myna snap's dictation daemon
(`com.canonical.Myna.Dictation`) from inside the shell's own profile:
`RegisterClient`/`UnregisterClient`, the state and level properties and
their change signals. The `dbus-myna-dictation-client` plug is that
client edge; the image gadget connects it to `myna:dictation`. snapd only
generates the dbus rules when the plug and the slot carry the same name,
so the plug is named after the daemon. Without the connection the
extension still loads and starts the renderer, but every call to the
daemon is AppArmor-denied (found in a live session).

Starting the renderer is itself a confinement problem. The shell is a
snap app, so the extension's `snap run myna.hud` dies in snap-confine:
the seccomp filter the confined caller inherited is carried across exec
and `setns(CLONE_NEWNS)` is not in it ("cannot join mount namespace of
pid 1"). The pinned extension detects the confined shell and asks snapd's
user-session privileged desktop launcher to start the myna snap's hidden
renderer entry (`myna_hud.desktop`, from the myna snap's
`snap/gui/hud.desktop`) instead, then adopts the window by its sandboxed
app id (`myna_hud`) at `window-created`, so the DOCK typing still happens
before the first map. The image must build the myna snap from a myna
commit that ships that entry (PR canonical/myna#126).

A renderer snapd started is snapd's process, and a confined shell cannot
signal it across snap labels. The renderer exposes a `quit` action on its
`GtkApplication`, and the `dbus-myna-hud-client` plug is the client edge
the extension uses to activate it (`org.gtk.Actions` on
`com.canonical.Myna.Hud`); the image gadget connects it to `myna:hud`.
`disable()` activates the action and waits for `com.canonical.Myna.Hud` to
vanish, so the user's "off" stops the HUD even though snapd owns it.

## Notification policy for the desktop slot

The `desktop` slot is the app-provided slot snapped desktop clients
(Myna, snap-store, ...) connect to; on Core the implicit core slot is an
empty stub that provides no session services. Notification traffic is
the one pair of rules in snapd's desktop interface that is still
hardcoded to `peer=(label="{plasmashell,unconfined}")` on the connected
plug side and `peer=(label=unconfined)` on the permanent slot side
(`interfaces/builtin/desktop.go`), instead of the
`###SLOT_SECURITY_TAGS###` / `###PLUG_SECURITY_TAGS###` label
expressions every neighbouring rule in those snippets uses. A confined
notification server - this snap's `gnome-shell-notifications` app, and
the `gnome-shell` app in the greeter/wizard sessions - is therefore
denied the receive, and the confined client is denied the send (verified
live: `label="snap.myna.myna"` <-> `label=
"snap.ubuntu-desktop-session.gnome-shell-notifications"`). No slot
attribute or snapcraft policy can widen either rule: the client-side
rule is generated from the interface, not from this snap. The fix
belongs in snapd's desktop interface; the comment on the slot records
the exact change.

For the isolated-container filtered D-Bus proxy, the receiving session
services accept the proxy parent label `snap.distrobox.toolboxd`:
snapd's dbus slot policy emits receiver rules for the allowlisted
services (`org.freedesktop.Notifications`, `org.freedesktop.ScreenSaver`,
`org.gnome.ScreenSaver`, `org.kde.StatusNotifierWatcher`), and the
desktop slot permanent policy accepts the proxy for the shell's
notification fallback, StatusNotifierWatcher and ScreenSaver fallback.
The dbus slots are scoped in `snap/snapcraft.yaml` to their owning apps
(`gnome-shell-notifications`, `gnome-shell-screensaver`,
`gsd-screensaver-proxy`, `gnome-shell`) so the receiver rules do not
land in every app profile. The general confined-desktop-client
notification gap (for example `snap.myna.myna` to
`gnome-shell-notifications`) remains open, and the KDE
`plasma-desktop-session` is not covered by these receiver rules.

## Polkit authentication agent

The Shell is the session's GUI polkit authentication agent: GNOME Shell's
`js/ui/components/polkitAgent.js` registers with polkitd when the user
session starts, and the `polkit-agent` interface supplies the rules
(`RegisterAuthenticationAgent`, the `AuthenticationAgent` callbacks, the
accounts-daemon lookups and the setuid helper in its subprofile). The
session snap declared the `polkit-agent` plug but referenced it only from
`gnome-control-center`, so the shell's profile had no PolicyKit rules:
`RegisterAuthenticationAgent` was AppArmor-denied ("Failed to register
AuthenticationAgent") and `auth_admin` actions had no GUI agent - the
prompt had to be served with `pkttyagent` over SSH. The `gnome-shell` app
now references the plug too; the image gadget already connects the
snap-level plug to the implicit `:polkit-agent` slot.
