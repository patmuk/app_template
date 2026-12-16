#!/usr/bin/env bash
# Removes a shell with all that only it needs: its folder, its recipes, its
# parts of the docs, the bridge's tests, xtask and remove_sample.sh, and its
# toolchain – the files in nix/ no remaining shell needs, their lines in
# flake.nix, the inputs in flake.lock. The CLI stays, and the last shell is
# not removed: with one left, the marks, the parts on this
# script (`>>> remove-shell`) and the script go too.
#
#   xtask/remove_shell.sh swift_ui|kotlin|flutter
#
# What is for some shells only is marked with their names: a block between
# `>>> shell:<names>` and `<<< shell:<names>`, or a line that ends in
# `shell:<names>`. `a,b` goes when neither stays, `a+b` when one is missing.
#
# Needs bash, perl, find.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$root"

refuse() {
    echo "remove-shell: $1" >&2
    exit 1
}

[ $# -eq 1 ] || refuse "which shell? swift_ui, kotlin or flutter"
removed="$1"
case "$removed" in
    swift_ui | kotlin | flutter) ;;
    *) refuse "'$removed' is no shell: one of swift_ui, kotlin, flutter" ;;
esac
[ -d "shells/shell_$removed" ] || refuse "there is no shell_$removed here"

kept=()
for shell in swift_ui kotlin flutter; do
    if [ "$shell" != "$removed" ] && [ -d "shells/shell_$shell" ]; then kept+=("$shell"); fi
done
[ ${#kept[@]} -gt 0 ] || refuse "shell_$removed is the last shell: the app keeps at least one"

# stays <shell>…: whether one of them is kept.
stays() {
    local shell
    for shell in "$@"; do
        if [[ " ${kept[*]} " == *" $shell "* ]]; then return 0; fi
    done
    return 1
}

# The marked parts. With one shell left the marks themselves go.
marked=()
for file in justfile flake.nix rust-toolchain.toml .gitignore README.md LLM/*.md \
    shells/MinimumOS.xcconfig xtask/src/shells/mod.rs xtask/remove_sample.sh xtask/icon/make_icon.swift \
    app_wiring/*_shell_bridge/Cargo.toml; do
    if [ -f "$file" ]; then marked+=("$file"); fi
done
KEPT="${kept[*]}" perl -i -ne '
    BEGIN {
        %kept = map { $_ => 1 } split / /, $ENV{KEPT};
        $last = keys(%kept) == 1;
        $mark = qr/(?:#|\/\/|<!--)/;
        sub stays {
            my ($names) = @_;
            return scalar grep { !grep { !$kept{$_} } split /\+/ } split /,/, $names;
        }
        # A line the file keeps; after a part that went, two blank lines
        # become one.
        sub keep {
            my ($line) = @_;
            my $blank = $line eq "\n";
            print $line unless $gone && $blank && $blank_before;
            $gone = 0 unless $blank;
            $blank_before = $blank;
        }
    }
    if (defined $block) {
        # Inside a block that goes.
        undef $block if /^\s*$mark <<< shell:\Q$block\E(?: -->)?$/;
    } elsif (/^\s*$mark >>> shell:([\w,+]+)(?: -->)?$/) {
        if (!stays($1)) { ($block, $gone) = ($1, 1) } elsif (!$last) { keep($_) }
    } elsif (/^\s*$mark <<< shell:[\w,+]+(?: -->)?$/) {
        keep($_) unless $last;
    } elsif ($last && /^\s*$mark >>> remove-shell(?: -->)?$/) {
        ($notes, $gone) = (1, 1);
    } elsif ($notes) {
        undef $notes if /^\s*$mark <<< remove-shell(?: -->)?$/;
    } elsif (/^(.*?)\s*$mark shell:([\w,+]+)(?: -->)?( \|)?$/) {
        my ($line, $names, $cell) = ($1, $2, $3 // "");
        if (stays($names)) { keep($last ? "$line$cell\n" : $_) } else { $gone = 1 }
    } elsif (/^ +shell_(swift_ui|kotlin|flutter)\//) {
        # A layout lists the folder of a shell, with what is said of it.
        $listed = !$kept{$1};
        keep($_) unless $listed;
    } elsif (/^ {20,}/ && $listed) {
    } else {
        $listed = 0;
        keep($_);
    }
    if (eof) { ($gone, $blank_before, $listed) = (0, 0, 0) }
' "${marked[@]}"

# The stacks of the rules the shells are written in.
for stack in swift:swift_ui kotlin:kotlin flutter:flutter "apple:swift_ui flutter"; do
    # shellcheck disable=SC2086 # the shells are words
    stays ${stack#*:} || STACK="${stack%%:*}" perl -pi -e 's/`$ENV{STACK}`, // if /^`rust`/' LLM/LLM_PROJECT.md
done

# The toolchains, the bridge's and the tools' parts.
rm -f "xtask/src/shells/$removed.rs"
stays swift_ui flutter || rm -f nix/apple.nix shells/MinimumOS.xcconfig
stays kotlin flutter || rm -f nix/android.nix
stays swift_ui kotlin || rm -f xtask/build_number.sh
if ! stays flutter; then
    rm -f nix/flutter.nix app_wiring/*_shell_bridge/rust-toolchain.toml \
        app_wiring/*_shell_bridge/tests/todo_from_dart.rs \
        app_wiring/*_shell_bridge/tests/flutter_fixtures.rs \
        app_wiring/*_shell_bridge/tests/support/flutter_fixtures.rs
fi

# flake.lock without the inputs flake.nix no longer names, as nix writes it.
perl -MJSON::PP -0 -e '
    my ($path) = @ARGV;
    open my $in, "<", $path or die "$path: $!";
    my $lock = decode_json(<$in>);
    open my $flake, "<", "flake.nix" or die "flake.nix: $!";
    my $nix = <$flake>;
    my ($nodes, $root) = ($lock->{nodes}, $lock->{root});
    my $inputs = $nodes->{$root}{inputs};
    for my $input (keys %$inputs) {
        delete $inputs->{$input} unless $nix =~ /^    \Q$input\E(?:\.url)? =/m;
    }
    my (%reached, @open);
    @open = ($root);
    while (defined(my $name = shift @open)) {
        next if $reached{$name}++;
        push @open, grep { !ref } values %{ $nodes->{$name}{inputs} // {} };
    }
    delete @$nodes{ grep { !$reached{$_} } keys %$nodes };
    open my $out, ">", $path or die "$path: $!";
    print $out JSON::PP->new->pretty->canonical->indent_length(2)->space_before(0)->encode($lock);
' flake.lock

# The folder goes last: a run that fails before here can be run again.
rm -rf "shells/shell_${removed:?}"
if [ ${#kept[@]} -eq 1 ]; then rm -f xtask/remove_shell.sh; fi

echo "shell_$removed is removed; left: ${kept[*]}, and the CLI."
