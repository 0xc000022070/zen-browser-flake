# Zen Browser

This is a nix flake for the Zen browser.

## Features

- Linux and macOS support
- Available for _x86_64_ and _aarch64_
- Support for _twilight_ and _beta_
- [Policies can be modified via Home Manager and unwrapped package override](../examples/02-policies-configuration.nix)
- Fast & Automatic updates via GitHub Actions
- Browser update checks are disabled by default
- The default twilight version is reliable and reproducible
- [Declarative \[Work\]Spaces (including themes, icons, containers)](../examples/09-spaces-themes.nix)
- [Declarative keyboard shortcuts with version protection](../examples/11-keyboard-shortcuts.nix)
- [Declarative mods installation from Zen theme store](../examples/05-mods-installation.nix)
- [Declarative extension buttons pinned to the toolbar](../examples/19-extension-buttons.nix)
- [Declarative Boosts (zaps, focus, CSS and JavaScript per site)](../examples/21-boosts.nix)

_A flake for Zen Browser that lets you fine-tune more than other flakes._

## Installation

Just add it to your NixOS `flake.nix` or home-manager:

```nix
inputs = {
  zen-browser = {
    url = "github:0xc000022070/zen-browser-flake";
    inputs = {
      # IMPORTANT: To ensure compatibility with the latest Firefox version, use nixpkgs-unstable.
      nixpkgs.follows = "nixpkgs";
      home-manager.follows = "home-manager";
    };
  };
  # ...
}
```

> [!NOTE]
> **Beta Branch**: To keep the flake input only sync with beta updates, use
> `inputs.zen-browser.url = "github:0xc000022070/zen-browser-flake/beta"`.

### Integration

> [!IMPORTANT]
> Use the **twilight** package to guarantee reproducibility, the artifacts of
> that package are re-uploaded to this repository. However, if you don't agree
> with that and want to use the official artifacts, use **twilight-official**.

<details>
<summary><h4>Home Manager</h4></summary>

```nix
{
  # home.nix
  imports = [
    inputs.zen-browser.homeModules.beta
    # or inputs.zen-browser.homeModules.twilight
    # or inputs.zen-browser.homeModules.twilight-official
  ];

  programs.zen-browser = {
    enable = true;
    setAsDefaultBrowser = true;
  };
}
```

Then build your Home Manager configuration:

```shell
$ home-manager switch
```

Check the [Home Manager Reference](#home-manager-reference) and my rice
[here](https://github.com/luisnquin/nixos-config/blob/main/home/modules/programs/browser/zen.nix)!
:)

</details>

<details>
<summary><h4>With environment.systemPackages or home.packages</h4></summary>

To integrate `Zen Browser` into your NixOS/Home Manager configuration, add the
following to your `environment.systemPackages` or `home.packages`:

```nix
# options are: 'x86_64-linux', 'aarch64-linux' and 'aarch64-darwin'

inputs.zen-browser.packages."${pkgs.stdenv.hostPlatform.system}".default # beta
inputs.zen-browser.packages."${pkgs.stdenv.hostPlatform.system}".beta
inputs.zen-browser.packages."${pkgs.stdenv.hostPlatform.system}".twilight
# IMPORTANT: this package relies on the twilight release artifacts from the
# official zen repo and those artifacts are always replaced, causing hash mismatch
inputs.zen-browser.packages."${pkgs.stdenv.hostPlatform.system}".twilight-official

# you can even override the package policies
inputs.zen-browser.packages."${pkgs.stdenv.hostPlatform.system}".default.override {
  extraPolicies = {
      DisableAppUpdate = true;
      DisableTelemetry = true;
      # more and more
  };
}
```

Afterwards you can just build your configuration

```shell
$ sudo nixos-rebuild switch # or home-manager switch
```

</details>

### Start the browser

```shell
$ zen-beta # or zen-twilight
```

## Configuration Examples

See the `examples/` directory for standalone configuration examples:

| Example                                                                       | Description                               |
| ----------------------------------------------------------------------------- | ----------------------------------------- |
| [01-basic-home-manager.nix](../examples/01-basic-home-manager.nix)               | Minimal Home Manager setup                |
| [02-policies-configuration.nix](../examples/02-policies-configuration.nix)       | System policies (policies.json)           |
| [02a-policies-preferences.nix](../examples/02a-policies-preferences.nix)         | Locked preferences (policies.Preferences) |
| [02b-settings-preferences.nix](../examples/02b-settings-preferences.nix)         | User settings (profiles.\*.settings)      |
| [03-policies-package-override.nix](../examples/03-policies-package-override.nix) | Package-level policy override             |
| [04-extensions.nix](../examples/04-extensions.nix)                               | Firefox addons, managed storage config    |
| [04b-extensions-rycee.nix](../examples/04b-extensions-rycee.nix)                 | Firefox addons via rycee.nix, ext storage |
| [05-mods-installation.nix](../examples/05-mods-installation.nix)                 | Zen theme store mods                      |
| [06-search-engines.nix](../examples/06-search-engines.nix)                       | Custom search engines                     |
| [07-bookmarks.nix](../examples/07-bookmarks.nix)                                 | Bookmark organization                     |
| [08-containers.nix](../examples/08-containers.nix)                               | Multi-container setup                     |
| [09-spaces-themes.nix](../examples/09-spaces-themes.nix)                         | Spaces with themes                        |
| [10-pinned-tabs.nix](../examples/10-pinned-tabs.nix)                             | Pinned tabs, folders, space-scoped pins   |
| [11-keyboard-shortcuts.nix](../examples/11-keyboard-shortcuts.nix)               | Keyboard shortcut overrides               |
| [12-userchrome-css.nix](../examples/12-userchrome-css.nix)                       | userChrome CSS customization              |
| [13-complete-setup.nix](../examples/13-complete-setup.nix)                       | Full real-world configuration             |
| [14-native-messaging.nix](../examples/14-native-messaging.nix)                   | Native messaging hosts (1Password, etc.)  |
| [15-joined-tabs.nix](../examples/15-joined-tabs.nix) | Joined tabs configuration  |                                          |
| [16-environment-variables](../examples/16-environment-variables.nix) | Environment variables (themes, etc.)                  |
| [17-live-folders](../examples/17-live-folders.nix) | Live folders (Issues, etc)  |                                           |
| [18-space-routing](../examples/18-space-routing.nix) | Space routing  |                                           |
| [19-extension-buttons](../examples/19-extension-buttons.nix) | Extension buttons pinned to the toolbar  |                                           |
| [20-sine-mods](../examples/20-sine-mods.nix) | Sine mods (Linux only)  |                                           |
| [21-boosts](../examples/21-boosts.nix) | Boosts: per-site zaps, focus, CSS and JavaScript  |                                           |
## Home Manager Reference

This module is based on Home Manager's
[mkFirefoxModule](https://github.com/nix-community/home-manager/blob/67f60ebce88a89939fb509f304ac554bcdc5bfa6/modules/programs/firefox/mkFirefoxModule.nix#L207).
Refer to the examples above for common patterns.

Core options:

- `enable` (boolean): Enable Home Manager config
- `setAsDefaultBrowser` (boolean): Set Zen as default for URLs and file types

> [!IMPORTANT]
> macOS users need to configure `programs.zen-browser.darwinDefaultsId` first.
> See [home-manager options](https://home-manager-options.extranix.com/?query=programs.firefox.darwinDefaultsId&release=master).

## Configuration Layers

Three distinct configuration layers, stored differently:

| Layer                  | File                                                                    | Storage       | User Can Override |
| ---------------------- | ----------------------------------------------------------------------- | ------------- | ----------------- |
| **System Policies**    | [02-policies-configuration.nix](../examples/02-policies-configuration.nix) | policies.json | No (enforced)     |
| **Locked Preferences** | [02a-policies-preferences.nix](../examples/02a-policies-preferences.nix)   | policies.json | No (enforced)     |
| **User Settings**      | [02b-settings-preferences.nix](../examples/02b-settings-preferences.nix)   | prefs.js      | Yes (defaults)    |

## Profile Configuration

Profiles support many sub-options. See examples directory for:

- **Extensions**: [04-extensions.nix](../examples/04-extensions.nix), [04b-extensions-rycee.nix](../examples/04b-extensions-rycee.nix), [19-extension-buttons.nix](../examples/19-extension-buttons.nix)
- **Mods**: [05-mods-installation.nix](../examples/05-mods-installation.nix) (Zen theme store)
- **Search**: [06-search-engines.nix](../examples/06-search-engines.nix) (custom search shortcuts)
- **Bookmarks**: [07-bookmarks.nix](../examples/07-bookmarks.nix)
- **Containers**: [08-containers.nix](../examples/08-containers.nix)
- **Spaces**: [09-spaces-themes.nix](../examples/09-spaces-themes.nix) with custom gradient themes
- **Pinned Tabs**: [10-pinned-tabs.nix](../examples/10-pinned-tabs.nix) with folder grouping
- **Keyboard Shortcuts**: [11-keyboard-shortcuts.nix](../examples/11-keyboard-shortcuts.nix)
- **Boosts**: [21-boosts.nix](../examples/21-boosts.nix), see [Boosts](#boosts)
- **userChrome.css**: [12-userchrome-css.nix](../examples/12-userchrome-css.nix)

### Boosts

Per-site tweaks, declared under `profiles.<name>.boosts.<host>`:

```nix
programs.zen-browser.profiles.default.boosts = {
  "www.youtube.com".zaps = ["#related"]; # hide these elements
  "en.wikipedia.org".focus = ["#content"]; # hide everything else
  "news.ycombinator.com".css = "body { max-width: 900px; margin: auto; }";
};
```

| Option  | Type            | Default  | Description                                                                                  |
| ------- | --------------- | -------- | -------------------------------------------------------------------------------------------- |
| `name`  | string          | the host | Name shown in the site panel                                                                 |
| `zaps`  | list of strings | `[]`     | CSS selectors of elements to hide                                                            |
| `focus` | list of strings | `[]`     | CSS selectors of the only elements to keep. No effect on pages where none match              |
| `css`   | lines           | `""`     | CSS applied to the site. Needs `!important` to override the site's own rules                 |
| `js`    | lines           | `""`     | JavaScript run once per top-level page load with the page's privileges. Requires Zen 1.28b or later |

- **Hosts** match exactly: `www.example.com` and `example.com` are different sites. No scheme, port or path.
- **Selectors**: right-click the element, choose _Inspect_ and use its tag (`article`), id (`#related`) or class (`.ad-banner`). Or zap it in Zen's Boost editor and read what it saved:

  ```shell
  $ nix run nixpkgs#mozlz4a -- -d ~/.config/zen/<profile>/zen-boosts.jsonlz4 /dev/stdout | jq '.[].boostEntries[].boostData.zapSelectors'
  ```

- **Boosts made in the browser** are kept. Zen applies one boost per site though, and on every switch the declared one becomes active, so copy over anything you still want from a browser-made boost on the same host.
- **Colors, font and size** have no options; what you set in the Boost editor on a declared boost is kept.
- **Name, zaps, focus, CSS and JS** edited in the browser on a declared boost are replaced on every switch, even when the option is unset.
- **Removing** a declared boost from your config removes it, and its code, from the profile.
- Code ends up world-readable in the Nix store, so keep secrets out of `js`.

### Browser State Management

> [!NOTE]
> **Close Zen browser before `home-manager switch`** if you declare:
>
> - Any `spaces` (with or without `spacesForce`)
> - Any `pins` (with or without `pinsForce`)
> - Any `containers` (with or without `containersForce`)
> - Any `keyboardShortcuts`
> - Any `extensionButtons`
> - Any `boosts`

If you only declare simple options like policies/extensions/bookmarks, rebuilding while Zen is open is ok.

Spaces, pins, and containers are stored in `zen-sessions.jsonlz4` (Mozilla LZ4 compressed JSON). The activation script:

1. Checks if Zen is running via `lsof path/to/profile/.parentlock`—skips the update with a warning (activation still succeeds) if browser is open
2. Decompresses zen-sessions.jsonlz4 from LZ4 to JSON
3. Modifies it with jq to apply your declared config
4. Recompresses back to LZ4
5. Restores backup on any failure

Browser must be closed because the file is locked in memory while Zen runs. With `pinsForce = true`, `pinsForceAction` (default `demote`) selects whether undeclared pinned or essential tabs are removed or demoted to normal tabs; with `pinsForce = false`, no changes are made to pins.

## Showcase

Here are some user configurations that showcase different setups using this flake:

- [ch1bo](https://github.com/ch1bo/dotfiles/blob/master/home-modules/browser/zen.nix)
- [luisnquin](https://github.com/luisnquin/nixos-config/blob/main/home/modules/programs/browser/zen/default.nix)
- [skifli](https://github.com/skifli/nixos/blob/main/users/programs/browser/zen.nix)

## 1Password

Zen has to be manually added to the list of browsers that 1Password will
communicate with. See [this wiki article](https://wiki.nixos.org/wiki/1Password)
for more information. To enable 1Password integration, you need to add the
browser identifier to the file `/etc/1password/custom_allowed_browsers`.

```nix
environment.etc = {
  "1password/custom_allowed_browsers" = {
    text = ''
      .zen-wrapped
    ''; # or just "zen" if you use unwrapped package
    mode = "0755";
  };
};
```

## Native Messaging

To
[enable communication between the browser and native applications](https://developer.mozilla.org/en-US/docs/Mozilla/Add-ons/WebExtensions/Native_messaging),
you can use the following configuration pattern.

### With Home Manager

Check the [Home Manager Reference](#home-manager-reference).

### With package override

```nix
{
  home.packages = [
    (
      inputs.zen-browser.packages."${pkgs.stdenv.hostPlatform.system}".default.override {
        nativeMessagingHosts = [pkgs.firefoxpwa];
      }
    )
  ];
}
```

## Troubleshooting

### Missing configuration after update

1. The release [1.18.6b](https://github.com/zen-browser/desktop/releases/tag/1.18.6b)
   changed the configuration location.
   Please move your configuration from ~/.zen to ~/.config/zen and restart the browser

   ```bash
   mkdir -p ~/.config/zen
   mv ~/.zen/* ~/.config/zen/
   rmdir ~/.zen
   ```

   Then change every occurrence of ".zen" to ".config/zen" in:
   - `.config/zen/<profile_name>/extensions.json`
   - `.config/zen/<profile_name>/pkcs11.txt`
   - `.config/zen/<profile_name>/chrome_debugger_profile/pkcs11.txt`

   Then run zen in safe mode once and close it (it will perform the required migrations):

   ```bash
   # or zen-twilight
   zen-beta --safe-mode
   ```

2. Please check that you're using the wrapped version of the package.
   The -unwrapped variants should not be used directly. Instead, they should be wrapped with wrapFirefox or custom wrappers.

Alternatively, you can review [this discussion](https://github.com/zen-browser/desktop/discussions/12366#discussioncomment-15810794) in the official Zen Browser repository.

#### The requested URL returned error: 404

This usually happens when the Zen team deletes a beta release from the official
repository. They do this to keep only stable artifacts available. See
[#105](https://github.com/0xc000022070/zen-browser-flake/issues/105#issuecomment-3243452133)
and
[#112](https://github.com/0xc000022070/zen-browser-flake/issues/112#issuecomment-3262519193)
for further context.

You can either revert your nix input update or wait until CI refreshes
[sources.json](../sources.json).

#### Zen not seeing my GPU

Make sure that you update your flake.lock as to sync up nixpkgs version. Or make
zen follow your system nixpkgs by using `inputs.nixpkgs.follows = "nixpkgs"`
(assuming your nixpkgs input is named nixpkgs).

Check
[No WebGL context](https://github.com/0xc000022070/zen-browser-flake/issues/86)
for details.

#### 1Password constantly requires password

You may want to set `policies.DisableAppUpdate = false;` in your policies.json
file. See [#48](https://github.com/0xc000022070/zen-browser-flake/issues/48).

## Contributing

Before contributing, please make sure that your code is formatted correctly by
running

```shell
$ nix fmt
```

## LICENSE

This project is licensed under the [MIT License](./LICENSE).
