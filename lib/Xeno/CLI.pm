use v5.40;
use experimental qw[class builtin];

class Xeno::CLI {
    use Getopt::Long qw[GetOptionsFromArray :config no_auto_abbrev no_ignore_case bundling pass_through];
    use File::Basename ();
    use File::Spec;
    use Xeno;
    use Xeno::ABI;
    use Xeno::Fetch;
    use Xeno::Lockfile;
    use Xeno::Recipe;
    use Xeno::Repo;
    use Xeno::Spec;
    use Xeno::Store;
    use Xeno::Util;
    use Xeno::UX;
    #
    field $stdout : param : reader = \*STDOUT;
    field $stderr : param : reader = \*STDERR;
    field $xeno   : param : reader = undef;
    field $ux     : param : reader = undef;
    #
    ADJUST {
        $xeno //= Xeno->default;
        $ux   //= Xeno::UX->new;
    }
    #
    method _out (@msg) { print {$stdout} @msg, "\n"; }
    method _err (@msg) { print {$stderr} @msg, "\n"; }

    method _format_bytes ($bytes) {
        return '0 B' unless defined $bytes && $bytes > 0;
        my @units = qw[B KB MB GB TB];
        my $idx   = 0;
        my $sz    = $bytes;
        while ( $sz >= 1024 && $idx < $#units ) {
            $sz /= 1024;
            $idx++;
        }
        return sprintf( $idx == 0 ? '%d %s' : '%.2f %s', $sz, $units[$idx] );
    }

    method run (@argv) {
        my $target_abi_str;
        my $plat_str;
        my $arch_str;
        my $linkage_str;
        my $no_system;
        my $color;
        my $help;
        my $version;
        GetOptionsFromArray(
            \@argv,
            'abi=s'      => \$target_abi_str,
            'plat=s'     => \$plat_str,
            'arch=s'     => \$arch_str,
            'linkage=s'  => \$linkage_str,
            'no-system!' => \$no_system,
            'color!'     => \$color,
            'h|help'     => \$help,
            'V|version'  => \$version
            ) or
            return 2;

        if ($help) {
            $self->cmd_help();
            return 0;
        }
        if ($version) {
            $self->cmd_version();
            return 0;
        }

        # Apply global CLI environment/ABI overrides
        $ENV{NO_COLOR}    = 1 if defined $color && !$color;
        $ENV{FORCE_COLOR} = 1 if defined $color && $color;
        my $target_abi = $xeno->target_abi;
        if ( defined $target_abi_str ) {
            $target_abi = Xeno::ABI->parse($target_abi_str);
        }
        if ( defined $plat_str || defined $arch_str || defined $linkage_str ) {
            $target_abi = Xeno::ABI->from_target( base => $target_abi, plat => $plat_str, arch => $arch_str, linkage => $linkage_str );
        }

        # Configure instance session if overrides were requested
        my $session
            = ( defined $target_abi_str || defined $plat_str || defined $arch_str || defined $linkage_str || defined $no_system ) ?
            Xeno->new( store => $xeno->store, target_abi => $target_abi, host_abi => $xeno->host_abi, no_system => $no_system // $xeno->no_system ) :
            $xeno;
        my $cmd = shift @argv // 'help';
        $cmd = lc trim($cmd);
        my %dispatch = (
            install       => sub { $self->cmd_install( $session, @argv ) },
            info          => sub { $self->cmd_info( $session, @argv ) },
            exec          => sub { $self->cmd_exec( $session, @argv ) },
            run           => sub { $self->cmd_exec( $session, @argv ) },
            env           => sub { $self->cmd_env( $session, @argv ) },
            lock          => sub { $self->cmd_lock( $session, @argv ) },
            remove        => sub { $self->cmd_remove( $session, @argv ) },
            rm            => sub { $self->cmd_remove( $session, @argv ) },
            gc            => sub { $self->cmd_gc( $session, @argv ) },
            providers     => sub { $self->cmd_providers( $session, @argv ) },
            update        => sub { $self->cmd_update( $session, @argv ) },
            search        => sub { $self->cmd_search( $session, @argv ) },
            scan          => sub { $self->cmd_scan( $session, @argv ) },
            list          => sub { $self->cmd_list( $session, @argv ) },
            download      => sub { $self->cmd_download( $session, @argv ) },
            export        => sub { $self->cmd_export( $session, @argv ) },
            import        => sub { $self->cmd_import( $session, @argv ) },
            clean         => sub { $self->cmd_clean( $session, @argv ) },
            test          => sub { $self->cmd_test( $session, @argv ) },
            repo          => sub { $self->cmd_repo( $session, @argv ) },
            'add-repo'    => sub { $self->cmd_add_repo( $session, @argv ) },
            'list-repo'   => sub { $self->cmd_list_repo( $session, @argv ) },
            'rm-repo'     => sub { $self->cmd_rm_repo( $session, @argv ) },
            'update-repo' => sub { $self->cmd_update_repo( $session, @argv ) },
            help          => sub { $self->cmd_help(@argv); 0 },
            version       => sub { $self->cmd_version();   0 }
        );
        my $handler = $dispatch{$cmd} // sub {
            $self->_err("Unknown command '$cmd'. Run 'xeno --help' for usage.");
            return 2;
        };
        return eval { $handler->() } // do {
            my $err = $@ || "Command '$cmd' failed\n";
            $self->_err($err);
            return 1;
        };
    }

    method cmd_help (@) {
        $self->_out(<<~'END_HELP');
        Usage: xeno <command> [options] [arguments]

        Commands:
          install     Resolve and build/install packages into the sandbox store
          info        Inspect flags, directories, and metadata for a package
          exec        Execute a command within a package's runtime environment
          env         Output shell export commands or JSON for a package environment
          lock        Resolve dependencies and generate or update xeno.lock
          remove      Unpin packages from roots (with optional --gc)
          gc          Mark-and-sweep prune unreferenced store slots and workdirs
          list        List packages installed in the store
          scan        Verify installed store slots for missing or broken paths
          search      Search recipe repositories for packages
          download    Download a package's declared source archive or git tree
          export      Export an installed package slot to a tarball or directory
          import      Import a package slot bundle into the store
          clean       Remove cached downloads/repos or leftover work directories
          test        Force a rebuild and run a recipe's test verification hook
          repo        Manage recipe repositories (list/add/remove/sync)
          providers   List registered providers for the active platform
          update      Fast-forward pull all configured recipe repositories
          help        Show this help summary
          version     Display Xeno version

        Global Options:
          --abi <key>      Target ABI key (e.g. linux-a64-gnu-libstdcxx-shared)
          --plat <os>      Target OS platform override (e.g. linux, macosx, windows)
          --arch <arch>    Target architecture override (e.g. x64, a64, r64)
          --linkage <kind> Target linkage override (shared or static)
          --no-system      Disable read-only host system probes for unqualified specs
          --no-color       Disable ANSI color escape sequences
          -h, --help       Show help summary
          -V, --version    Display Xeno version
        END_HELP
    }
    method cmd_version () { $self->_out( 'Xeno v' . ( Xeno->VERSION // '0.0.1' ) ) }

    method cmd_install ( $session, @args ) {
        my $ver;
        my @with;
        my @without;
        my %opts;
        my $locked;
        my $lockfile;
        my $dry_run;
        my $pin = true;
        my $yes;
        my $menu;
        GetOptionsFromArray(
            \@args,
            'v|version=s' => \$ver,
            'with=s@'     => \@with,
            'without=s@'  => \@without,
            'o|opt=s%'    => \%opts,
            'locked!'     => \$locked,
            'lockfile=s'  => \$lockfile,
            'dry-run!'    => \$dry_run,
            'pin!'        => \$pin,
            'y|yes!'      => \$yes,
            'menu!'       => \$menu
            ) or
            return 2;
        #
        my @specs = @args;
        if ( !@specs ) {

            # Try reading x_xeno from META.json if in a distribution directory
            if ( my $mpath = Xeno::Meta->find_meta('.') ) {
                if ( my $meta = Xeno::Meta->from_file($mpath) ) {
                    my $resolved = $meta->resolve_specs( $session->target_abi );
                    @specs = ( $resolved->{requires}->@*, $resolved->{requires_tool}->@* );
                }
            }
        }
        die "No packages specified to install\n" unless @specs;
        #
        my %install_opts = (
            ( defined $ver      ? ( version  => $ver )      : () ),
            ( @with             ? ( with     => \@with )    : () ),
            ( @without          ? ( without  => \@without ) : () ),
            ( %opts             ? ( opts     => \%opts )    : () ),
            ( $locked           ? ( locked   => true )      : () ),
            ( defined $lockfile ? ( lockfile => $lockfile ) : () ),
            pin_roots => $pin
        );
        my $resolver = $session->_make_resolver(%install_opts);
        my $plan
            = $locked ?
            Xeno::Lockfile->read_file( $lockfile // 'xeno.lock' )->to_plan( $resolver, strict => true, target_abi => $resolver->target_abi ) :
            $resolver->plan(@specs);

        # Interactive package feature configuration menu (--menu)
        if ( $menu && $ux->is_interactive && @specs == 1 ) {
            my ($root_node) = values $plan->{nodes}->%*;
            if ( defined $root_node->{recipe} && %{ $root_node->{recipe}->options_spec } ) {
                my $ospec = $root_node->{recipe}->options_spec;
                my @tree_items;
                for my $k ( sort keys %$ospec ) {
                    my $meta = $ospec->{$k};
                    next unless ( $meta->{type} // '' ) eq 'bool' || ( $meta->{type} // '' ) eq 'tristate';
                    push @tree_items, { id => $k, label => ( $meta->{description} // $k ), val => $root_node->{options}{$k} ? true : false };
                }
                if (@tree_items) {
                    my $chosen = $ux->toggle_tree( "Configure Features for " . $root_node->{name} . ':', \@tree_items );
                    for my ( $k, $v )( $chosen->%* ) {
                        $install_opts{opts}{$k} = $v;
                    }

                    # Re-plan with updated user features
                    $resolver = $session->_make_resolver(%install_opts);
                    $plan     = $resolver->plan(@specs);
                }
            }
        }

        # Dry-run output
        if ($dry_run) {
            $self->_out( "Plan for target ABI: " . $plan->{target_abi}->abi_key );
            for my $k ( $plan->{order}->@* ) {
                my $n   = $plan->{nodes}{$k};
                my $act = $n->{action};
                $self->_out( sprintf( "  %-14s %-20s %-12s [%s]", $act, $n->{name}, $n->{version} // 'latest', $n->{abi_key} ) );
            }
            return 0;
        }

        # Pre-install TUI confirmation using show_deps
        if ( $ux->is_interactive && !$yes ) {
            my $tree    = $resolver->plan_to_tree($plan);
            my $proceed = $ux->show_deps($tree);
            if ( !$proceed ) {
                $self->_out( $ux->red("Installation aborted by user.") );
                return 0;
            }
        }
        my $builder = $session->_make_builder(%install_opts);

        # Live multi-line TaskMonitor during build
        if ( $ux->is_interactive ) {
            $ux->task_reset();
            for my $k ( $plan->{order}->@* ) {
                my $n = $plan->{nodes}{$k};
                $ux->task_add( $n->{name}, "$n->{name}\@" . ( $n->{version} // 'latest' ) );
            }
            $builder->build_plan(
                $plan,
                pin_roots => $pin,
                on_event  => sub ( $event, $node, $detail = '' ) {
                    if ( $event eq 'start' ) {
                        $ux->task_update( $node->{name}, 'run', "[$detail]" );
                    }
                    elsif ( $event eq 'pass' ) {
                        $ux->task_update( $node->{name}, 'pass', $detail );
                    }
                    elsif ( $event eq 'fail' ) {
                        $ux->task_update( $node->{name}, 'fail', $detail );
                    }
                    elsif ( $event eq 'log' ) {
                        $ux->task_log($detail);
                    }
                    $ux->task_render();
                }
            );
            $ux->task_finish();
        }
        else {
            $builder->build_plan( $plan, pin_roots => $pin );
        }
        for my $rk ( $plan->{roots}->@* ) {
            my $n = $plan->{nodes}{$rk};
            $self->_out( sprintf( "%s Installed %s@%s (%s)", $ux->sym('pass_icon'), $n->{name}, $n->{version} // '0.0.0', $n->{slot} // 'system' ) );
        }
        return 0;
    }

    method cmd_info ( $session, @args ) {
        my $cflags;
        my $libs;
        my $ffi;
        my $bin;
        my $json;
        my $prefix;
        my $depgraph;
        my $format;
        GetOptionsFromArray( \@args, 'cflags' => \$cflags, 'libs' => \$libs, 'ffi' => \$ffi, 'bin' => \$bin, 'json' => \$json, 'prefix' => \$prefix,
            'depgraph!' => \$depgraph, 'format=s' => \$format )
            or
            return 2;
        my $spec = shift @args // die "info requires a package spec\n";
        if ($depgraph) {
            return $self->cmd_depgraph( $session, $spec, $format // 'plain' );
        }
        my $r = $session->receipt($spec);

        if ($json) {
            $self->_out( $r->to_json( pretty => true ) );
            return 0;
        }
        if ($cflags) {
            $self->_out( $r->cflags_string );
            return 0;
        }
        if ($libs) {
            $self->_out( $r->libs_string );
            return 0;
        }
        if ($ffi) {
            $self->_out($_) for $r->ffi_libs;
            return 0;
        }
        if ($bin) {
            $self->_out($_) for $r->bin_dirs;
            return 0;
        }
        if ($prefix) {
            $self->_out( $r->prefix // '' );
            return 0;
        }

        # Default summary
        $self->_out( sprintf( "%s@%s", $r->name, $r->version // '0.0.0' ) );
        $self->_out( "  Kind:     " . $r->kind );
        $self->_out( "  Provider: " . $r->provider . ' (' . $r->source . ')' );
        $self->_out( "  ABI:      " . $r->abi_key );
        $self->_out( "  Prefix:   " . ( $r->prefix // 'none' ) );
        $self->_out( "  Cflags:   " . $r->cflags_string )                    if $r->cflags_string ne '';
        $self->_out( "  Libs:     " . $r->libs_string )                      if $r->libs_string ne '';
        $self->_out( "  FFI:      " . ( $r->primary_shared_lib // 'none' ) ) if $r->kind eq 'library';
        return 0;
    }

    my sub _dot_escape ($s) {
        $s =~ s/(["\\])/\\$1/g;
        return $s;
    }

    method cmd_depgraph ( $session, $spec, $format = 'plain' ) {
        my $plan = $session->_make_resolver->plan($spec);
        my %nodes = $plan->{nodes}->%*;
        my @roots = $plan->{roots}->@*;

        if ( $format eq 'json' ) {
            my %out;
            for my $k ( sort keys %nodes ) {
                my $n = $nodes{$k};
                $out{$k} = {
                    name     => $n->{name},
                    version  => $n->{version},
                    provider => $n->{provider},
                    action   => $n->{action},
                    deps     => [ map { $_->{key} } ( $n->{edges} // [] )->@* ]
                };
            }
            $self->_out( Xeno::Util::encode_json( { roots => \@roots, nodes => \%out }, pretty => true ) );
            return 0;
        }
        if ( $format eq 'dot' ) {
            $self->_out('digraph xeno_deps {');
            $self->_out('  rankdir=LR;');
            for my $k ( sort keys %nodes ) {
                my $n    = $nodes{$k};
                my $node = _dot_escape( $n->{name} . '@' . ( $n->{version} // 'latest' ) );
                $self->_out("  \"$node\";");
                for my $e ( ( $n->{edges} // [] )->@* ) {
                    my $d = $nodes{ $e->{key} } // next;
                    my $dn = _dot_escape( $d->{name} . '@' . ( $d->{version} // 'latest' ) );
                    $self->_out("  \"$node\" -> \"$dn\";");
                }
            }
            $self->_out('}');
            return 0;
        }

        my %seen;
        my $print;
        $print = sub ($k, $depth) {
            my $n = $nodes{$k} // return;
            $self->_out( ( '  ' x $depth ) . $n->{name} . '@' . ( $n->{version} // 'latest' ) . " [$n->{action}]" );
            return if $seen{$k}++;
            for my $e ( ( $n->{edges} // [] )->@* ) {
                $print->( $e->{key}, $depth + 1 );
            }
        };
        $print->( $_, 0 ) for @roots;
        return 0;
    }

    method cmd_search ( $session, @args ) {
        my $json;
        my $all;
        GetOptionsFromArray( \@args, 'json' => \$json, 'all|a' => \$all ) or return 2;
        my @patterns = @args ? @args : ('*');
        my $repo     = eval { $session->repo } // undef;
        my @groups;
        for my $p (@patterns) {
            my @results;
            if ($repo) {
                @results = eval { $repo->search_details($p) };
                @results = () if $@;
            }
            if ($all) {
                for my $r ( $session->list ) {
                    next unless ( $r->name // '' ) =~ /\Q$p\E/i;
                    push @results, {
                        name        => $r->name,
                        version     => $r->version,
                        description => 'installed',
                        provider    => $r->provider,
                        repo        => 'store'
                    };
                }
            }
            push @groups, { query => $p, results => \@results };
        }
        if ($json) {
            $self->_out( Xeno::Util::encode_json( \@groups, pretty => true ) );
            return 0;
        }
        my $total = 0;
        $total += scalar( $_->{results}->@* ) for @groups;
        if ( $total == 0 ) {
            $self->_out("No packages found.");
            return 0;
        }
        $self->_out('The package names:');
        for my $g (@groups) {
            $self->_out( "    $g->{query}:" );
            for my $item ( $g->{results}->@* ) {
                my $nv = $item->{name} . ( defined( $item->{version} ) ? "-$item->{version}" : '' );
                my $ds = defined( $item->{description} ) && $item->{description} ne '' ? ": $item->{description}" : '';
                my $in = $item->{repo} // $item->{provider} // 'recipe';
                $self->_out("      -> $nv$ds (in $in)");
            }
        }
        return 0;
    }

    method cmd_scan ( $session, @args ) {
        my $json;
        GetOptionsFromArray( \@args, 'json' => \$json ) or return 2;
        my @res = $session->store->scan_packages(@args);
        if ($json) {
            $self->_out(
                Xeno::Util::encode_json(
                    [   map {
                            {   name    => $_->{receipt}->name,
                                version => $_->{receipt}->version,
                                status  => $_->{status},
                                missing => $_->{missing}
                            }
                    } @res
                    ],
                    pretty => true
                )
            );
            return 0;
        }
        if ( !@res ) {
            $self->_out("No packages installed.");
            return 0;
        }
        my %by_pkg;
        for my $item (@res) {
            my $r = $item->{receipt};
            push $by_pkg{ $r->name . '-' . ( $r->version // 'latest' ) }->@*, $item;
        }
        for my $pkg_ver ( sort keys %by_pkg ) {
            $self->_out("$pkg_ver:");
            for my $item ( $by_pkg{$pkg_ver}->@* ) {
                my $r     = $item->{receipt};
                my $short = defined( $r->digest ) ? substr( $r->digest, 0, 8 ) : 'empty';
                my $abi   = $r->abi_key // 'system';
                $abi =~ s/-/ /g;
                my $status = $item->{status} eq 'ok' ? '' : ', broken';
                $self->_out("  -> $short: $abi$status");
                if ( $r->options && %{ $r->options } ) {
                    my $opts = $r->options;
                    my $ostr = join( ',', map { "$_=$opts->{$_}" } sort keys %$opts );
                    $self->_out("    -> {$ostr}") if $ostr ne '';
                }
                if ( $item->{status} ne 'ok' && $item->{missing}->@* ) {
                    $self->_out( "    missing: " . join( ', ', $item->{missing}->@* ) );
                }
            }
        }
        return 0;
    }

    method cmd_list ( $session, @args ) {
        my $json;
        my $verbose;
        GetOptionsFromArray( \@args, 'json' => \$json, 'verbose|v' => \$verbose ) or return 2;
        my $name = shift @args;
        my @items = $session->list( defined($name) && $name ne '' ? ( name => $name ) : () );
        if ($json) {
            $self->_out( Xeno::Util::encode_json( [ map { $_->to_hash } @items ], pretty => true ) );
            return 0;
        }
        for my $r (@items) {
            my $short = defined( $r->digest ) ? substr( $r->digest, 0, 8 ) : '-';
            my $line  = sprintf( '%-16s %-10s %-28s %s', $r->name, $r->version // '-', $r->abi_key // '-', $short );
            if ($verbose) {
                my $opts = $r->options;
                my $ostr = join(
                    ',',
                    map {
                        my $v = $opts->{$_};
                        builtin::is_bool($v) ? ( $v ? "+$_" : "-$_" ) : "$_=$v"
                    } sort keys %$opts
                );
                $line .= " [$ostr]" if $ostr ne '';
            }
            $self->_out($line);
        }
        return 0;
    }

    method cmd_download ( $session, @args ) {
        my $out_dir = 'packages';
        GetOptionsFromArray( \@args, 'outputdir|output|o=s' => \$out_dir ) or return 2;
        die "Usage: xeno download [--outputdir DIR] <spec>...\n" unless @args;
        my $repo   = eval { $session->repo } // undef;
        my $fetcher = Xeno::Fetch->new;
        for my $spec_str (@args) {
            my $sp = $spec_str isa Xeno::Spec ? $spec_str : Xeno::Spec->parse($spec_str);
            my $recipe = $repo ? $repo->load( $sp->name ) : undef;
            die "Cannot download '" . $sp->name . "': no recipe found\n" unless defined $recipe;
            my $ver  = $recipe->select_version( $sp->version );
            my $eval = $recipe->evaluate(
                $session->target_abi,
                host_abi => $session->host_abi,
                version  => $ver,
                options  => $sp->options
            );
            my $src = ( $eval->{sources} // [] )->[0]
                // die "Cannot download '$spec_str': no source URL defined in recipe\n";
            my $dest;
            if ( defined $src->{git_url} || ( defined $src->{url} && $fetcher->is_git_url( $src->{url} ) ) ) {
                my $gurl = $src->{git_url} // $src->{url};
                $dest = File::Spec->catdir( $out_dir, $sp->name );
                $fetcher->checkout_git( $gurl, $dest, ref => $src->{ref} // $src->{commit} // $src->{tag} // $ver );
                $self->_out("Cloned $spec_str -> $dest");
            }
            else {
                my $url  = $src->{url} // die "Cannot download '$spec_str': no source URL defined in recipe\n";
                ( my $fname = $url ) =~ s/[?#].*\z//;
                $fname = File::Basename::basename($fname);
                $fname = $sp->name . '-' . ( $ver // 'latest' ) . '.tar.gz' unless defined $fname && $fname =~ /\S/;
                $dest = File::Spec->catfile( $out_dir, $fname );
                $fetcher->download( $url, $dest, sha256 => $src->{sha256} );
                $self->_out("Downloaded $spec_str -> $dest");
            }
        }
        return 0;
    }

    method cmd_export ( $session, @args ) {
        my $dest;
        GetOptionsFromArray( \@args, 'outputdir|output|o=s' => \$dest ) or return 2;
        my $spec = shift @args // die "Usage: xeno export [-o dest.tar.gz] <spec>\n";
        if ( !defined $dest ) {
            my $r = $session->receipt($spec);
            ( my $sname = $spec ) =~ s/[^A-Za-z0-9._+-]/_/g;
            $dest = "$sname-" . ( $r->version // 'latest' ) . '.tar.gz';
        }
        my $saved = $session->export_package( $spec, $dest );
        $self->_out("Exported $spec to $saved");
        return 0;
    }

    method cmd_import ( $session, @args ) {
        my $src;
        my $force;
        my $pin = true;
        GetOptionsFromArray( \@args, 'inputdir|input|i=s' => \$src, 'force!' => \$force, 'pin!' => \$pin ) or return 2;
        $src //= shift @args // die "Usage: xeno import -i <bundle.tar.gz> [--force] [--no-pin]\n";
        my $r = $session->import_package( $src, force => $force // false, pin => $pin );
        $self->_out(
            sprintf(
                'Imported %s@%s (%s) -> %s',
                $r->name,
                $r->version // '?',
                substr( $r->digest // '', 0, 8 ),
                $r->prefix // ''
            )
        );
        return 0;
    }

    method cmd_clean ( $session, @args ) {
        my $cache;
        my $work;
        my $dry_run;
        GetOptionsFromArray( \@args, 'cache!' => \$cache, 'work!' => \$work, 'dry-run!' => \$dry_run ) or return 2;
        my $clean_all = !$cache && !$work;
        my $freed     = 0;
        if ( $cache || $clean_all ) {
            my $res = $session->store->clean_cache( dry_run => $dry_run // false );
            $freed += $res->{freed_bytes};
            my $verb = $res->{dry_run} ? '[dry-run] Would remove' : 'Removed';
            $self->_out( "$verb " . scalar( $res->{removed}->@* ) . " cache director(ies) under $res->{cache_dir}" );
        }
        if ( $work || $clean_all ) {
            my $res = $session->store->prune_work( dry_run => $dry_run // false );
            $freed += $res->{freed_bytes};
            my $verb = $res->{dry_run} ? '[dry-run] Would remove' : 'Removed';
            $self->_out( "$verb " . scalar( $res->{removed}->@* ) . " work director(ies)" );
        }
        $self->_out( 'Freed ' . $self->_format_bytes($freed) ) unless $dry_run;
        return 0;
    }

    method cmd_test ( $session, @args ) {
        my $skip_test;
        GetOptionsFromArray( \@args, 'skip-test!' => \$skip_test ) or return 2;
        my $spec = shift @args // die "Usage: xeno test [--skip-test] <spec>\n";
        my $plan = $session->_make_resolver->plan($spec);
        for my $key ( $plan->{order}->@* ) {
            my $node = $plan->{nodes}{$key};
            if ( $node->{action} eq 'reuse_store' && defined $node->{recipe} ) {
                $node->{action} = 'build';
            }
        }
        my $builder = $session->_make_builder;
        my $built = $builder->build_plan( $plan, pin_roots => true, force => true, skip_test => $skip_test // false );
        for my $rk ( $plan->{roots}->@* ) {
            my $r = $built->{receipts}{$rk};
            $self->_out( sprintf( '[ok] %s@%s tested', $r->name, $r->version // '?' ) );
        }
        return 0;
    }

    method cmd_repo ( $session, @args ) {
        my $sub = shift @args // 'list';
        return $self->cmd_list_repo( $session, @args )   if $sub eq 'list';
        return $self->cmd_add_repo( $session, @args )    if $sub eq 'add';
        return $self->cmd_rm_repo( $session, @args )     if $sub eq 'remove' || $sub eq 'rm';
        return $self->cmd_update_repo( $session, @args ) if $sub eq 'sync' || $sub eq 'update';
        die "Unknown repo action '$sub'\n";
    }

    method cmd_add_repo ( $session, @args ) {
        my ( $name, $url, $branch ) = @args;
        die "Usage: xeno repo add <name> <url> [branch]\n" unless defined $name && defined $url;
        $session->repo->add_repo( name => $name, url => $url, branch => $branch );
        $session->repo->save_repos;
        $self->_out("Added repository '$name'");
        return 0;
    }

    method cmd_list_repo ( $session, @args ) {
        my $json;
        GetOptionsFromArray( \@args, 'json' => \$json ) or return 2;
        my @repos = $session->repo->list_repos;
        if ($json) {
            $self->_out( Xeno::Util::encode_json( \@repos, pretty => true ) );
            return 0;
        }
        for my $r (@repos) {
            $self->_out( sprintf( '%-12s %s', $r->{name}, $r->{url} // $r->{raw_url} // '-' ) );
        }
        return 0;
    }

    method cmd_rm_repo ( $session, @args ) {
        my $all;
        GetOptionsFromArray( \@args, 'all' => \$all ) or return 2;
        if ($all) {
            for my $r ( $session->repo->list_repos ) {
                $session->repo->remove_repo( $r->{name} );
            }
            $session->repo->save_repos;
            $self->_out("Removed all repositories.");
            return 0;
        }
        my $name = shift @args // die "Usage: xeno repo remove [--all] <name>\n";
        my $removed = $session->repo->remove_repo($name);
        $session->repo->save_repos;
        $self->_out( $removed ? "Removed repository '$name'" : "No repository named '$name'" );
        return 0;
    }

    method cmd_update_repo ( $session, @args ) {
        my $name = shift @args;
        if ( defined $name ) {
            $session->repo->sync_repo( $name, update => true );
            $self->_out("Updated repository '$name'.");
        }
        else {
            my @synced = $session->repo->update;
            $self->_out( 'Updated ' . scalar(@synced) . ' repository(s).' );
        }
        return 0;
    }

    method cmd_exec ( $session, @args ) {
        my @specs;
        my @cmd;
        for ( my $i = 0; $i < @args; $i++ ) {
            if ( $args[$i] eq '--' ) {
                @cmd = @args[ $i + 1 .. $#args ];
                last;
            }
            push @specs, $args[$i];
        }
        die "Usage: xeno exec <spec>... -- <command> [args...]\n" unless @cmd;
        my $r   = @specs      ? scalar $session->receipt(@specs) : undef;
        my $env = defined($r) ? $r->build_env( \%ENV )           : \%ENV;
        local %ENV = %$env;
        exec(@cmd);
        die "exec failed: $!\n";
    }

    method cmd_env ( $session, @args ) {
        my $json;
        my $shell;
        GetOptionsFromArray( \@args, 'json' => \$json, 'shell=s' => \$shell ) or return 2;
        my @specs = @args;
        die "env requires at least one package spec\n" unless @specs;
        my $env = $session->env(@specs);
        if ($json) {
            $self->_out( Xeno::Util::encode_json( $env, pretty => true ) );
            return 0;
        }
        my $is_win_cmd = $session->target_abi->is_windows && ( !defined($shell) || lc($shell) eq 'cmd' );
        for my $k ( sort keys %$env ) {
            next if exists $ENV{$k} && defined $ENV{$k} && $ENV{$k} eq $env->{$k};
            my $v = $env->{$k};
            if ($is_win_cmd) {
                $self->_out("set $k=$v");
            }
            else {
                $v =~ s/([\\"\$])/\\$1/g;
                $self->_out("export $k=\"$v\"");
            }
        }
        return 0;
    }

    method cmd_lock ( $session, @args ) {
        my $file = 'xeno.lock';
        my $merge;
        GetOptionsFromArray( \@args, 'file=s' => \$file, 'merge!' => \$merge ) or return 2;
        my @specs = @args;
        if ( !@specs && -f 'META.json' ) {
            if ( my $meta = Xeno::Meta->from_file('META.json') ) {
                @specs = $meta->all_specs( $session->target_abi );
            }
        }
        die "lock requires at least one package spec (or META.json with x_xeno)\n" unless @specs;
        my $resolver = $session->_make_resolver;
        my $plan     = $resolver->plan(@specs);
        my $new_lock = Xeno::Lockfile->from_plan($plan);
        if ( $merge && -f $file ) {
            my $existing = Xeno::Lockfile->read_file($file);
            $new_lock = $existing->merge( $new_lock, overwrite => true );
        }
        $new_lock->write_file($file);
        $self->_out( "Wrote lockfile '$file' (" . scalar( keys $new_lock->entries->%* ) . " entries)" );
        return 0;
    }

    method cmd_remove ( $session, @args ) {
        my $gc;
        my $yes;
        GetOptionsFromArray( \@args, 'gc!' => \$gc, 'y|yes!' => \$yes ) or return 2;
        my $target = shift @args // die "remove requires a package name or digest\n";
        if ( $ux->is_interactive && !$yes ) {
            my $ok = $ux->ask_bool( "Are you sure you want to remove '$target'?", false );
            return 0 unless $ok;
        }
        my $res      = $session->store->remove( $target, gc => $gc // false );
        my $unpinned = $res->{unpinned};
        if (@$unpinned) {
            $self->_out("Unpinned roots:");
            for my $rt (@$unpinned) {
                $self->_out( "  - $rt->{name} (" . substr( $rt->{digest}, 0, 12 ) . ")" );
            }
        }
        else {
            $self->_out("No pinned roots matched '$target'");
        }
        if ( my $gcr = $res->{gc} ) {
            $self->_out( "Pruned " . scalar( $gcr->{removed}->@* ) . " slots, freed " . $self->_format_bytes( $gcr->{freed_bytes} ) );
        }
        return 0;
    }

    method cmd_gc ( $session, @args ) {
        my $dry_run;
        my $keep_latest;
        my $lock_file;
        my $yes;
        GetOptionsFromArray( \@args, 'dry-run!' => \$dry_run, 'keep-latest!' => \$keep_latest, 'lock=s' => \$lock_file, 'y|yes!' => \$yes ) or
            return 2;
        my @extra_roots;
        if ( defined $lock_file && -f $lock_file ) {
            my $lock = Xeno::Lockfile->read_file($lock_file);
            push @extra_roots, $lock->all_digests;
        }
        if ( !$dry_run && $ux->is_interactive && !$yes ) {
            my $preview = $session->store->gc( dry_run => true, keep_latest => $keep_latest // false, extra_roots => \@extra_roots );
            if ( !@{ $preview->{removed} } && !@{ $preview->{work_removed} } ) {
                $self->_out("Store is already clean. Nothing to prune.");
                return 0;
            }
            $self->_out(
                sprintf(
                    "Garbage collection will free %s across %d slots.",
                    $self->_format_bytes( $preview->{freed_bytes} ),
                    scalar @{ $preview->{removed} }
                )
            );
            my $ok = $ux->ask_bool( "Proceed with deletion?", false );
            return 0 unless $ok;
        }
        my $rep    = $session->store->gc( dry_run => $dry_run // false, keep_latest => $keep_latest // false, extra_roots => \@extra_roots );
        my $prefix = $rep->{dry_run} ? '[dry-run] Would prune' : 'Pruned';
        $self->_out(
            sprintf(
                "%s %d slots, %d workdirs, freeing %s",
                $prefix,
                scalar( $rep->{removed}->@* ),
                scalar( $rep->{work_removed}->@* ),
                $self->_format_bytes( $rep->{freed_bytes} )
            )
        );
        for my $rm ( $rep->{removed}->@* ) {
            $self->_out("  - $rm->{name}\@$rm->{version} ($rm->{slot})");
        }
        return 0;
    }

    method cmd_providers ( $session, @args ) {
        my $all;
        GetOptionsFromArray( \@args, 'all!' => \$all ) or return 2;
        my @provs = Xeno->providers( all => $all // false, abi => $session->target_abi );
        $self->_out( sprintf( "%-12s %-10s %-8s %s", qw[PROVIDER KIND MODE PLATFORMS] ) );
        $self->_out( '-' x 50 );
        for my $p (@provs) {
            $self->_out( sprintf( "%-12s %-10s %-8s %s", $p->{name}, $p->{kind}, $p->{mode}, join( ', ', $p->{os}->@* ) ) );
        }
        return 0;
    }

    method cmd_update ( $session, @args ) {
        my @synced = eval { $session->repo->update };
        if ( my $err = $@ ) {
            die $err;
        }
        $self->_out( 'Updated ' . scalar(@synced) . " recipe repository(s)" );
        return 0;
    }
}
#
1;
