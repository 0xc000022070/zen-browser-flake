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

my $source = do { local $/; open my $fh, '<', $ARGV[0] or die; <$fh> };

call('Marionette:SetContext', {value => 'chrome'});
call('WebDriver:SetTimeouts', {script => 180000});
my $value = call('WebDriver:ExecuteScript', {script => $source, args => $json->decode($ARGV[1])})->{value};
print $json->encode($value), "\n";
