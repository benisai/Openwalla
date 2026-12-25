#!/usr/bin/perl
# Structured UCI fixture with saved deltas, commit, and revert semantics.
use strict;
use warnings;
use JSON::PP;
my $dir = $ENV{OPENWALLA_MODE_CONFIG};
while (@ARGV && $ARGV[0] =~ /^-/) {
  my $flag = shift @ARGV;
  $dir = shift @ARGV if $flag eq '-c';
}
my $action = shift @ARGV // '';
my $arg = shift @ARGV // '';
my ($key, $value) = split /=/, $arg, 2;
my ($config, $section, $option) = split /\./, $key, 3;
my $file = "$dir/$config";
my $stage = "$dir/.staged-$config";
sub read_json {
  my ($path) = @_;
  return {} unless -f $path;
  open my $f, '<', $path or die $!;
  local $/;
  return decode_json(<$f>);
}
my $data = read_json(-f $stage ? $stage : $file);
if ($action eq 'get') {
  exit 1 unless defined $section && exists $data->{$section};
  my $item = defined $option ? $data->{$section}{$option} : $data->{$section}{'.type'};
  exit 1 unless defined $item;
  print ref($item) eq 'ARRAY' ? join(' ', @$item) : $item;
  print "\n";
} elsif ($action eq 'show') {
  for my $name (sort keys %$data) {
    print "$config.$name=$data->{$name}{'.type'}\n";
  }
} elsif ($action eq 'changes') {
  print "$config.pending=1\n" if -f $stage;
} elsif ($action eq 'commit') {
  rename $stage, $file or die $! if -f $stage;
} elsif ($action eq 'revert') {
  unlink $stage;
} else {
  my $fail = "$dir/fail-set";
  if (-f $fail && $action eq 'set') {
    open my $f, '<', $fail or die $!;
    my $target = <$f>; chomp $target;
    if ($key eq $target) { unlink $fail; exit 1; }
  }
  if ($action eq 'set') {
    if (defined $option) { $data->{$section}{$option} = $value; }
    else { $data->{$section} = {'.type' => $value}; }
  } elsif ($action eq 'add_list') {
    my $old = $data->{$section}{$option};
    my @list = ref($old) eq 'ARRAY' ? @$old : defined($old) ? ($old) : ();
    push @list, $value;
    $data->{$section}{$option} = \@list;
  } elsif ($action eq 'delete') {
    exit 1 unless defined $option && exists $data->{$section}{$option};
    delete $data->{$section}{$option};
  } else { exit 1; }
  open my $f, '>', $stage or die $!;
  print $f encode_json($data);
}
