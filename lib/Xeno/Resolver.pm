use v5.40;
use experimental qw[class builtin];
#
class Xeno::Resolver v0.0.1 {
    use Xeno::ABI;
    use Xeno::Probe;
    use Xeno::Recipe;
    use Xeno::Spec;
    use Xeno::Store;
    use Xeno::Version;
    use Xeno::Version::Constraint;
    use Xeno::Util qw[values_equal];
    #
    field $store             : param : reader = undef;
    field $target_abi        : param : reader = undef;
    field $host_abi          : param : reader = undef;
    field $no_system         : param : reader = undef;
    field $dist_dirs         : param = undef;
    field $recipe_dirs       : param = undef;
    field $repo_dir          : param = undef;
    field $probe_opts        : param = {};
    field $provider_resolver : param = undef;
    #
    my %SYSTEM_MUTATING_PROVS = map { $_ => true } qw[apt brew dnf yum pacman apk zypper];
    my %PROBE_PROVS           = map { $_ => true } qw[pkgconfig cmake alien system];
    my %EXTERNAL_PROVS        = map { $_ => true } qw[xrepo vcpkg conan conda scoop github cargo nuget pip uv go npm bun winget pkg nix];
    #
    ADJUST {
        $host_abi   //= Xeno::ABI->host_abi;
        $target_abi //= $host_abi;
        $store      //= Xeno::Store->new;
        $no_system  //= ( $ENV{XENO_NO_SYSTEM} ? true : false );
        die "Resolver 'target_abi' must be a Xeno::ABI\n" unless $target_abi isa Xeno::ABI;
        die "Resolver 'host_abi' must be a Xeno::ABI\n"   unless $host_abi isa Xeno::ABI;
        die "Resolver 'store' must be a Xeno::Store\n"    unless $store isa Xeno::Store;
    }
    my sub node_key ( $name, $role, $abi ) {
        my $ak = $role eq 'tool' ? $abi->abi_key('binary') : $abi->abi_key('library');
        return "$name\0$role\0$ak";
    }
    my sub req_is_explicit_recipe ($req) { defined $req->{provider} && ( $req->{provider} eq 'recipe' || $req->{provider} eq 'dist' ) }

    method _make_probe ($abi) {
        return Xeno::Probe->new( target_abi => $abi, host_abi => $host_abi, $probe_opts->%* );
    }

    method _find_recipe ( $name, $provider ) {
        my %find_opts = (
            ( defined $dist_dirs   ? ( dist_dirs   => $dist_dirs )   : () ),
            ( defined $recipe_dirs ? ( recipe_dirs => $recipe_dirs ) : () ),
            ( defined $repo_dir    ? ( repo_dir    => $repo_dir )    : () )
        );
        if ( defined $provider && $provider eq 'dist' ) {
            return Xeno::Recipe->find_recipe( $name, %find_opts, dist => true );
        }
        return Xeno::Recipe->find_recipe( $name, %find_opts );
    }

    method _find_store_match ( $name, $abi, $constraint, $explicit_opts ) {
        my @entries = $store->list_installed($name);
        my @matches;
        for my $entry (@entries) {
            my $r    = $entry->{receipt};
            my $want = $abi->abi_key( $r->kind );
            next unless ( $r->abi_key // '' ) eq $want;
            if ( defined $constraint ) {
                next unless defined $r->version && eval { $constraint->satisfies( $r->version ) };
            }

            # Check explicit options against stored receipt options
            my $ropts   = $r->options;
            my $opts_ok = true;
            for my ( $k, $v )( $explicit_opts->%* ) {
                if ( !exists $ropts->{$k} || !values_equal( $ropts->{$k}, $v ) ) {
                    $opts_ok = false;
                    last;
                }
            }
            next unless $opts_ok;
            push @matches, $r;
        }
        return undef unless @matches;
        @matches = sort {
            ( eval { Xeno::Version::compare( $b->version // '0', $a->version // '0' ) } // 0 )
        } @matches;
        return $matches[0];
    }

    method _resolve_single_node ( $req, $warnings ) {
        my $name     = $req->{name};
        my $role     = $req->{role};
        my $abi      = $req->{abi};
        my $prov     = $req->{provider};
        my $con      = $req->{constraint};
        my $exp_opts = $req->{explicit_options};
        my $kind     = $role eq 'tool' ? 'binary' : 'library';

        # Build a merged Xeno::Spec representing the unified constraints
        my $merged_spec = Xeno::Spec->new( provider => $prov, name => $name, version => $con, options => $exp_opts );

        # System-mutating providers: host OS only
        if ( defined $prov && $SYSTEM_MUTATING_PROVS{$prov} ) {
            die "System package manager '${prov}::' cannot be used for cross-target '$abi'\n" if $abi->is_cross($host_abi);
            return $provider_resolver->( $merged_spec, $abi, $role )                          if defined $provider_resolver;
            return {
                key           => $req->{key},
                name          => $name,
                role          => $role,
                abi           => $abi,
                abi_key       => $abi->abi_key($kind),
                kind          => $kind,
                provider      => $prov,
                action        => 'provider_install',
                spec          => $merged_spec,
                version       => defined($con) ? $con->raw : undef,
                options       => { $exp_opts->%* },
                requires      => [],
                requires_tool => [],
                recommends    => [],
                conflicts     => [],
                sources       => [],
                digest        => undef
            };
        }

        # Explicit read-only probe providers (pkgconfig::, cmake::, alien::, system::)
        if ( defined $prov && $PROBE_PROVS{$prov} ) {
            my $probe   = $self->_make_probe($abi);
            my $receipt = $probe->probe( $merged_spec, kind => $kind, allow_unverified_options => true );
            die "Provider '${prov}::' could not locate compatible '$merged_spec' for ABI '$abi'\n" unless defined $receipt;
            return {
                key           => $req->{key},
                name          => $name,
                role          => $role,
                abi           => $abi,
                abi_key       => $receipt->abi_key,
                kind          => $receipt->kind,
                provider      => $receipt->provider,
                action        => 'reuse_system',
                receipt       => $receipt,
                spec          => $merged_spec,
                version       => $receipt->version,
                options       => $receipt->options,
                requires      => [],
                requires_tool => [],
                recommends    => [],
                conflicts     => [],
                sources       => [],
                digest        => $receipt->digest
            };
        }

        # External sandboxed CLI providers (xrepo::, vcpkg::, conan::, conda::, github::, etc.)
        if ( defined $prov && $EXTERNAL_PROVS{$prov} ) {
            return $provider_resolver->( $merged_spec, $abi, $role ) if defined $provider_resolver;
            return {
                key           => $req->{key},
                name          => $name,
                role          => $role,
                abi           => $abi,
                abi_key       => $abi->abi_key($kind),
                kind          => $kind,
                provider      => $prov,
                action        => 'provider_install',
                spec          => $merged_spec,
                version       => defined($con) ? $con->raw : undef,
                options       => { $exp_opts->%* },
                requires      => [],
                requires_tool => [],
                recommends    => [],
                conflicts     => [],
                sources       => [],
                digest        => undef
            };
        }

        # Explicit dist:: or recipe::, or unqualified spec
        die "Unknown package provider '$prov'\n" if defined $prov && $prov ne 'dist' && $prov ne 'recipe';
        my $recipe_path = $self->_find_recipe( $name, $prov );
        my $recipe      = defined $recipe_path ? Xeno::Recipe->load_file($recipe_path) : undef;
        die "No ${prov} recipe found for '$name'\n" if defined $prov && ( $prov eq 'dist' || $prov eq 'recipe' ) && !defined $recipe;

        # Check sandbox store first for unqualified / recipe
        if ( defined $recipe ) {
            try {
                my $eval  = $recipe->evaluate( $abi, host_abi => $host_abi, constraint => $con, options => $exp_opts );
                my $rkind = $role eq 'tool' ? ( $recipe->kind eq 'toolchain' ? 'toolchain' : 'binary' ) : $recipe->kind;
                return {
                    key              => $req->{key},
                    name             => $name,
                    role             => $role,
                    abi              => $abi,
                    abi_key          => $abi->abi_key($rkind),
                    kind             => $rkind,
                    provider         => ( $prov // 'recipe' ),
                    action           => 'recipe_pending',            # Finalized to reuse_store or build once child digests resolve
                    recipe           => $recipe,
                    recipe_hash      => $recipe->recipe_hash,
                    evaluation       => $eval,
                    spec             => $merged_spec,
                    version          => $eval->{version},
                    options          => $eval->{options},
                    explicit_options => $eval->{explicit_options},
                    requires         => $eval->{requires},
                    requires_tool    => $eval->{requires_tool},
                    recommends       => $eval->{recommends},
                    conflicts        => $eval->{conflicts},
                    sources          => $eval->{sources},
                    digest           => undef
                };
            }
            catch ($e) {
                die "Failed evaluating recipe '$name' for '$abi': $e";
            };
        }

        # No recipe on disk. Check store by name/abi/constraint/options
        if ( my $stored = $self->_find_store_match( $name, $abi, $con, $exp_opts ) ) {
            return {
                key           => $req->{key},
                name          => $name,
                role          => $role,
                abi           => $abi,
                abi_key       => $stored->abi_key,
                kind          => $stored->kind,
                provider      => $stored->provider,
                action        => 'reuse_store',
                receipt       => $stored,
                spec          => $merged_spec,
                version       => $stored->version,
                options       => $stored->options,
                requires      => [],
                requires_tool => [],
                recommends    => [],
                conflicts     => [],
                sources       => [],
                digest        => $stored->digest
            };
        }

        # Unqualified and not in store: Read-only Host / Sysroot Probe
        if ( !$no_system ) {
            my $probe   = $self->_make_probe($abi);
            my $receipt = $probe->probe( $merged_spec, kind => $kind );
            if ( defined $receipt ) {
                return {
                    key           => $req->{key},
                    name          => $name,
                    role          => $role,
                    abi           => $abi,
                    abi_key       => $receipt->abi_key,
                    kind          => $receipt->kind,
                    provider      => $receipt->provider,
                    action        => 'reuse_system',
                    receipt       => $receipt,
                    spec          => $merged_spec,
                    version       => $receipt->version,
                    options       => $receipt->options,
                    requires      => [],
                    requires_tool => [],
                    recommends    => [],
                    conflicts     => [],
                    sources       => [],
                    digest        => $receipt->digest
                };
            }
        }
        die "Could not resolve '$merged_spec' for ABI '$abi' (not in store, system, or recipes)\n";
    }

    method _merge_request ( $reqs, $spec, $role, $abi ) {
        my $name    = $spec->name;
        my $key     = node_key( $name, $role, $abi );
        my $changed = false;
        if ( !exists $reqs->{$key} ) {
            $reqs->{$key} = {
                key              => $key,
                name             => $name,
                role             => $role,
                abi              => $abi,
                provider         => $spec->provider,
                constraint       => $spec->version,
                explicit_options => $spec->options,
                dirty            => true
            };
            return ( $key, true );
        }
        my $cur = $reqs->{$key};

        # Provider unification
        if ( defined $spec->provider ) {
            if ( !defined $cur->{provider} ) {
                $cur->{provider} = $spec->provider;
                $changed = true;
            }
            elsif ( $cur->{provider} ne $spec->provider ) {
                die "Provider conflict for '$name': '$cur->{provider}' vs '" . $spec->provider . "'\n";
            }
        }

        # Version constraint intersection
        if ( defined $spec->version ) {
            if ( !defined $cur->{constraint} ) {
                $cur->{constraint} = $spec->version;
                $changed = true;
            }
            else {
                my $old_raw = $cur->{constraint}->raw;
                my $merged  = eval { $cur->{constraint}->and( $spec->version ) };
                die "Version conflict for '$name': $@" if $@;

                # Only mark dirty if the new constraint is not already identical
                if ( $spec->version->raw ne $old_raw ) {
                    $cur->{constraint} = $merged;
                    $changed = true;
                }
            }
        }

        # Explicit option merging (Explicit + Explicit mismatch => conflict)
        my $new_opts = $spec->options;
        for my ( $k, $v )( $new_opts->%* ) {
            if ( exists $cur->{explicit_options}{$k} ) {
                my $existing = $cur->{explicit_options}{$k};
                if ( !values_equal( $existing, $v ) ) {
                    die "Option conflict for '$name': option '$k' requested as both '$existing' and '$v'\n";
                }
            }
            else {
                $cur->{explicit_options}{$k} = $v;
                $changed = true;
            }
        }
        $cur->{dirty} = true if $changed;
        return ( $key, $changed );
    }

    method plan (@raw_specs) {
        die "plan() requires at least one package spec\n" unless @raw_specs;
        my @root_specs = map { $_ isa Xeno::Spec ? $_ : Xeno::Spec->parse($_) } @raw_specs;
        my %reqs;
        my %nodes;
        my @root_keys;
        my @warnings;
        my %disabled_optional;    # edges broken by optional cycles or unavailable recommends
        for my $rs (@root_specs) {
            my ($rk) = $self->_merge_request( \%reqs, $rs, 'target', $target_abi );
            push @root_keys, $rk;
        }

        # Fixed-point resolution loop until all constraints & options converge
        my $max_passes = 64;
        my $pass       = 0;
        while ( ++$pass <= $max_passes ) {
            my $any_dirty = false;
            for my $key ( sort keys %reqs ) {
                next unless $reqs{$key}{dirty};
                $any_dirty         = true;
                $reqs{$key}{dirty} = false;
                $nodes{$key}       = $self->_resolve_single_node( $reqs{$key}, \@warnings );
            }

            # Traverse graph from roots to discover & merge child edges, and check cycles
            my ( %visited, %on_stack );
            my @stack_frames;
            my $restart_walk = false;
            my $walk;
            $walk = sub ($k) {
                return if $visited{$k} || $restart_walk;
                my $node = $nodes{$k} // return;
                $on_stack{$k} = $#stack_frames;
                my @edges = (
                    ( map { { spec => $_, role => 'target', optional => false } } $node->{requires}->@* ),
                    ( map { { spec => $_, role => 'tool',   optional => false } } $node->{requires_tool}->@* ),
                    ( map { { spec => $_, role => 'target', optional => true } } $node->{recommends}->@* )
                );
                my @resolved_edges;
                for my $edge (@edges) {
                    my $cspec   = $edge->{spec};
                    my $crole   = $edge->{role};
                    my $cabi    = $crole eq 'tool' ? $host_abi : $target_abi;
                    my $ckey    = node_key( $cspec->name, $crole, $cabi );
                    my $edge_id = "$k->$ckey";
                    next if $disabled_optional{$edge_id};
                    if ( exists $on_stack{$ckey} ) {
                        if ( $edge->{optional} ) {
                            $disabled_optional{$edge_id} = true;
                            push @warnings, "Broke optional cycle on '$node->{name}' -> '" . $cspec->name . "'";
                            next;
                        }

                        # Scan backward along the active cycle for an optional edge to break
                        my $cycle_start = $on_stack{$ckey};
                        my $broke       = false;
                        for ( my $idx = $#stack_frames; $idx > $cycle_start; $idx-- ) {
                            my $fr = $stack_frames[$idx];
                            if ( $fr->{incoming_optional} ) {
                                $disabled_optional{ $fr->{incoming_edge_id} } = true;
                                push @warnings, "Broke optional cycle on '$fr->{parent_name}' -> '$fr->{name}'";
                                $broke        = true;
                                $restart_walk = true;
                                last;
                            }
                        }
                        return if $restart_walk;
                        if ( !$broke ) {
                            my @names = map { $_->{name} } @stack_frames[ $cycle_start .. $#stack_frames ];
                            my $trace = join ' -> ', @names, $cspec->name;
                            die "Dependency cycle detected: $trace\n";
                        }
                    }
                    if ( $edge->{optional} ) {
                        my $ok = eval {
                            my ( $added_k, $changed ) = $self->_merge_request( \%reqs, $cspec, $crole, $cabi );
                            if ( $reqs{$added_k}{dirty} ) {
                                $reqs{$added_k}{dirty} = false;
                                $nodes{$added_k} = $self->_resolve_single_node( $reqs{$added_k}, \@warnings );
                            }
                            1;
                        };
                        if ( !$ok ) {
                            $disabled_optional{$edge_id} = true;
                            push @warnings, "Skipping optional dependency '$cspec' for '$node->{name}': $@";
                            next;
                        }
                    }
                    else {
                        my ( $added_k, $changed ) = $self->_merge_request( \%reqs, $cspec, $crole, $cabi );
                        if ( $reqs{$added_k}{dirty} ) {
                            $reqs{$added_k}{dirty} = false;
                            $nodes{$added_k} = $self->_resolve_single_node( $reqs{$added_k}, \@warnings );
                        }
                    }
                    push @resolved_edges, { key => $ckey, role => $crole, optional => $edge->{optional} };
                    push @stack_frames,
                        {
                        key               => $ckey,
                        name              => $cspec->name,
                        parent_name       => $node->{name},
                        incoming_edge_id  => $edge_id,
                        incoming_optional => $edge->{optional}
                        };
                    $walk->($ckey);
                    pop @stack_frames;
                    return if $restart_walk;
                }
                $node->{edges} = \@resolved_edges;
                delete $on_stack{$k};
                $visited{$k} = true;
            };
            for my $rk (@root_keys) {
                push @stack_frames,
                    { key => $rk, name => $nodes{$rk}{name}, parent_name => undef, incoming_edge_id => undef, incoming_optional => false };
                $walk->($rk);
                pop @stack_frames;
                last if $restart_walk;
            }
            last unless $restart_walk || $any_dirty || grep { $_->{dirty} } values %reqs;
        }
        die "Resolver exceeded $max_passes convergence passes\n" if $pass > $max_passes;

        # Check declared conflicts across all resolved target nodes
        for my $k ( sort keys %nodes ) {
            my $node = $nodes{$k};
            for my $cspec ( $node->{conflicts}->@* ) {
                for my $ok ( sort keys %nodes ) {
                    next if $ok eq $k;
                    my $other = $nodes{$ok};
                    next unless $other->{name} eq $cspec->name;
                    next if $other->{role} eq 'tool' && $node->{role} eq 'target';
                    if ( !defined( $other->{version} ) || $cspec->matches_version( $other->{version} ) ) {
                        die "Conflict: '$node->{name}' forbids '$other->{name}' ($cspec)\n";
                    }
                }
            }
        }

        # Topological build order (dependencies before dependents)
        my ( %topo_seen, @order );
        my $topo_visit;
        $topo_visit = sub ($k) {
            return if $topo_seen{$k}++;
            my $node = $nodes{$k} // return;
            for my $edge ( ( $node->{edges} // [] )->@* ) {
                $topo_visit->( $edge->{key} );
            }
            push @order, $k;
        };
        $topo_visit->($_) for @root_keys;
        %nodes = map { $_ => $nodes{$_} } @order;

        # Finalize digests & Store hit checks in topological order (bottom-up Merkle!)
        for my $k (@order) {
            my $node = $nodes{$k};
            next unless $node->{action} eq 'recipe_pending';
            my @dep_digests = grep { defined $_ && $_ ne '' } map {
                my $ek = $_->{key};
                $_->{role} eq 'target' ? ( $nodes{$ek}{digest} ) : ();
            } ( $node->{edges} // [] )->@*;
            my $dig = $store->compute_digest(
                name         => $node->{name},
                version      => $node->{version},
                kind         => $node->{kind},
                recipe_hash  => $node->{recipe_hash},
                abi          => $node->{abi},
                options      => $node->{options},
                dependencies => \@dep_digests
            );
            $node->{digest}      = $dig;
            $node->{dep_digests} = \@dep_digests;

            # Unqualified spec: if not in store and system probe satisfies, reuse system unless --no-system
            my $slot = $store->slot_dir( name => $node->{name}, version => $node->{version}, abi_key => $node->{abi_key}, digest => $dig );
            $node->{slot} = $slot;
            if ( $store->has_slot($slot) ) {
                $node->{action}  = 'reuse_store';
                $node->{receipt} = $store->load_receipt($slot);
            }
            elsif ( !$no_system && !req_is_explicit_recipe( $reqs{$k} ) ) {
                my $probe   = $self->_make_probe( $node->{abi} );
                my $receipt = $probe->probe( $node->{spec}, kind => $node->{kind} );
                if ( defined $receipt ) {
                    $node->{action}  = 'reuse_system';
                    $node->{receipt} = $receipt;
                }
                else {
                    $node->{action} = 'build';
                }
            }
            else {
                $node->{action} = 'build';
            }
        }
        return {
            requests   => \@root_specs,
            roots      => \@root_keys,
            target_abi => $target_abi,
            host_abi   => $host_abi,
            nodes      => \%nodes,
            order      => \@order,
            link_order => [ reverse @order ],
            warnings   => \@warnings
        };
    }
};
#
1
