use strict;
use warnings;
use IO::Socket::INET;
use JSON::PP;

my $json = JSON::PP->new->utf8->canonical->allow_nonref;

my $sock = IO::Socket::INET->new(PeerAddr => '127.0.0.1', PeerPort => 2828)
  or die "marionette: $!";
my $buf = '';
my $msg_id = 0;

sub fill {
  my $got = sysread($sock, $buf, 65536, length $buf);
  die "marionette: connection closed" unless $got;
}

sub recv_msg {
  fill() until $buf =~ /^(\d+):/;
  my $size = $1;
  substr($buf, 0, length($size) + 1, '');
  fill() while length($buf) < $size;
  return $json->decode(substr($buf, 0, $size, ''));
}

sub call {
  my ($name, $params) = @_;
  my $payload = $json->encode([0, ++$msg_id, $name, $params // {}]);
  print $sock length($payload) . ':' . $payload;
  $sock->flush;
  my (undef, undef, $error, $result) = @{recv_msg()};
  die "$name: " . $json->encode($error) if $error;
  return $result;
}

recv_msg();
call('WebDriver:NewSession');

if ($ARGV[0] eq '--quit') {
  call('Marionette:Quit', {flags => ['eAttemptQuit']});
  exit 0;
}

my $source = <<'JS';
const [id, action, arg] = arguments;
return (async () => {
  const sleep = ms => new Promise(r => setTimeout(r, ms));
  const until = async (fn, what) => {
    for (let i = 0; i < 450; i++) {
      const value = await fn();
      if (value) {
        return value;
      }
      await sleep(200);
    }
    throw new Error(
      "timeout waiting for " + (typeof what === "function" ? what() : what)
    );
  };

  await gZenWorkspaces.promiseInitialized;
  if (action === "boot") {
    return true;
  }

  const tab = await until(
    () => gZenWorkspaces.allStoredTabs.find(t => t.id === id),
    () => "tab " + id + " among " + gZenWorkspaces.allStoredTabs.map(t => t.id).join(", ")
  );
  await until(() => tab._zenPinnedInitialState, "initial state of " + id);

  const entries = () =>
    (JSON.parse(SessionStore.getTabState(tab)).entries || []).map(e => e.url);
  const current = () => tab.linkedBrowser.currentURI.spec;
  const loaded = url =>
    until(
      () => current() === url && !tab.hasAttribute("busy"),
      id + " to load " + url + " (at " + current() + ")"
    );

  if (action === "select") {
    gBrowser.selectedTab = tab;
    await loaded(arg);
  } else if (action === "navigate") {
    gBrowser.selectedTab = tab;
    tab.linkedBrowser.fixupAndLoadURIString(arg, {
      triggeringPrincipal: Services.scriptSecurityManager.getSystemPrincipal(),
    });
    await loaded(arg);
  } else if (action === "reset") {
    gZenPinnedTabManager.resetPinnedTab(tab);
    await until(() => entries().length === 1, "reset of " + id);
    await sleep(1500);
  } else if (action === "edit") {
    const { ZenWindowSync } = ChromeUtils.importESModule(
      "resource:///modules/zen/ZenWindowSync.sys.mjs"
    );
    ZenWindowSync.setPinnedUrl(tab, arg);
  }
  // Location-change listeners decide the changed-URL indicator.
  await sleep(500);

  let sync;
  try {
    const { ZenSpacesSyncModel } = ChromeUtils.importESModule(
      "resource:///modules/zen/ZenSpacesSyncModel.sys.mjs"
    );
    ZenSpacesSyncModel.invalidate();
    sync = ZenSpacesSyncModel.projections().get(id)?.data?.url ?? null;
  } catch (ex) {
    sync = null;
  }

  const initial = tab._zenPinnedInitialState;
  return {
    initialUrl: initial?.entry?.url ?? null,
    initialTitle: initial?.entry?.title ?? null,
    initialImage: initial?.image ?? null,
    current: current(),
    entries: entries(),
    changed: tab.hasAttribute("zen-pinned-changed"),
    pinned: tab.pinned,
    essential: tab.hasAttribute("zen-essential"),
    workspace: tab.getAttribute("zen-workspace-id"),
    active: gZenWorkspaces.activeWorkspace,
    spaces: gZenWorkspaces.getWorkspaces().map(w => w.uuid),
    sync,
  };
})();
JS

call('Marionette:SetContext', {value => 'chrome'});
call('WebDriver:SetTimeouts', {script => 180000});
my $value = call('WebDriver:ExecuteScript', {script => $source, args => $json->decode($ARGV[0])})->{value};
print $json->encode($value), "\n";
