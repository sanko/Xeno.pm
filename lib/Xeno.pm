use v5.40;
use experimental qw[class builtin];
class Xeno v0.0.1 {
    use builtin qw[blessed];
    use Exporter              ();
    use Xeno::ABI             ();
    use Xeno::Build           ();
    use Xeno::Lockfile        ();
    use Xeno::Meta            ();
    use Xeno::Provider::xrepo ();
    use Xeno::Receipt         ();
    use Xeno::Repo            ();
    use Xeno::Resolver        ();
    use Xeno::Spec            ();
    use Xeno::Store           ();
    our @EXPORT_OK   = qw[install resolve receipt xs_args xs_args_from_meta env activate_env];
    our %EXPORT_TAGS = ( dsl => \@EXPORT_OK );
    field $store       : param : reader = undef;
    field $target_abi  : param : reader = undef;
    field $host_abi    : param : reader = undef;
    field $no_system   : param : reader = undef;
    field $dist_dirs   : param = undef;
    field $recipe_dirs : param = undef;
    field $repo_dir    : param = undef;
    field $repo        : param = undef;
    field $probe_opts  : param = {};
    field $cmd_runner  : param = undef;
    field $xrepo       : param = undef;
    ADJUST {
        $host_abi   //= Xeno::ABI->host_abi;
        $target_abi //= $host_abi;
        $store      //= Xeno::Store->new;
        $no_system  //= ( $ENV{XENO_NO_SYSTEM} ? true : false );
        $xrepo      //= Xeno::Provider::xrepo->new( cmd_runner => $cmd_runner );
    }

    sub import ( $class, @args ) {
        my ( $pkg, $file, $line ) = caller(0);
        if ( !@args && $pkg eq 'main' && ( $file eq '-e' || $file eq '-' ) ) {
            @args = (':dsl');
        }
        return unless @args;
        $class->Exporter::export_to_level( 1, $class, @args );
    }

    sub export {
        require Exporter;
        goto &Exporter::export;
    }

    sub default ($class) {
        state $inst;
        return $inst //= $class->new;
    }

    method repo () {
        return $repo //= Xeno::Repo->new;
    }

    sub _dispatch ( $class_or_self, @args ) {
        if ( blessed($class_or_self) && $class_or_self isa Xeno ) {
            return ( $class_or_self, @args );
        }
        if ( defined $class_or_self && !ref($class_or_self) && $class_or_self eq __PACKAGE__ ) {
            return ( __PACKAGE__->default, @args );
        }
        return ( __PACKAGE__->default, $class_or_self, @args );
    }

    sub perl_abi ( $class = __PACKAGE__, %ov ) {
        return Xeno::ABI->perl_abi(%ov);
    }

    sub _provider_registry () {
        return (
            { name => 'recipe',    kind => 'sandbox', mode => 'native', os => ['all'] },
            { name => 'dist',      kind => 'sandbox', mode => 'native', os => ['all'] },
            { name => 'github',    kind => 'sandbox', mode => 'native', os => ['all'] },
            { name => 'xrepo',     kind => 'sandbox', mode => 'cli',    os => ['all'] },
            { name => 'vcpkg',     kind => 'sandbox', mode => 'cli',    os => ['all'] },
            { name => 'conan',     kind => 'sandbox', mode => 'cli',    os => ['all'] },
            { name => 'conda',     kind => 'sandbox', mode => 'cli',    os => ['all'] },
            { name => 'scoop',     kind => 'sandbox', mode => 'cli',    os => ['windows'] },
            { name => 'pkgconfig', kind => 'probe',   mode => 'native', os => ['all'] },
            { name => 'cmake',     kind => 'probe',   mode => 'native', os => ['all'] },
            { name => 'alien',     kind => 'probe',   mode => 'native', os => ['all'] },
            { name => 'system',    kind => 'probe',   mode => 'native', os => ['all'] },
            { name => 'apt',       kind => 'system',  mode => 'cli',    os => [ 'linux',  'android' ] },
            { name => 'pacman',    kind => 'system',  mode => 'cli',    os => [ 'linux',  'windows' ] },
            { name => 'brew',      kind => 'system',  mode => 'cli',    os => [ 'macosx', 'linux' ] },
            { name => 'dnf',       kind => 'system',  mode => 'cli',    os => ['linux'] },
            { name => 'yum',       kind => 'system',  mode => 'cli',    os => ['linux'] },
            { name => 'apk',       kind => 'system',  mode => 'cli',    os => ['linux'] },
            { name => 'zypper',    kind => 'system',  mode => 'cli',    os => ['linux'] }
        );
    }

    sub providers ( $self_or_class, %opts ) {
        my ( $self, %rest ) = ( blessed($self_or_class) && $self_or_class isa Xeno ) ? ( $self_or_class, %opts ) : ( undef, %opts );
        my @all = _provider_registry();
        return @all if $rest{all};
        my $abi = $rest{abi} // ( defined $self ? $self->target_abi : Xeno::ABI->host_abi );
        return grep {
            my $oses = $_->{os};
            ( grep { $_ eq 'all' || $abi->is_plat($_) } @$oses ) ? true : false;
        } @all;
    }

    method _make_resolver (%ov) {
        my $abi = $ov{abi} // $ov{target_abi} // $target_abi;
        my $effective_repo_dir = exists $ov{repo_dir} ? $ov{repo_dir} : $repo_dir;
        my $repo_obj
            = exists $ov{repo}                         ? $ov{repo}
            : ( defined($effective_repo_dir) && $effective_repo_dir eq '' ? undef
                : $repo // Xeno::Repo->new );
        return Xeno::Resolver->new(
            store              => $store,
            target_abi         => $abi,
            host_abi           => $ov{host_abi}           // $host_abi,
            no_system          => $ov{no_system}          // $no_system,
            dist_dirs          => $ov{dist_dirs}          // $dist_dirs,
            recipe_dirs        => $ov{recipe_dirs}        // $recipe_dirs,
            repo_dir           => $effective_repo_dir,
            repo               => $repo_obj,
            probe_opts         => $ov{probe_opts}         // $probe_opts,
            fallback_providers => $ov{fallback_providers} // ['xrepo']
        );
    }

    method _make_builder (%ov) {
        return Xeno::Build->new(
            store              => $store,
            cmd_runner         => $ov{cmd_runner} // $cmd_runner,
            provider_installer => sub ( $node, $deps, $tools ) {
                my $p = $node->{provider};
                return $xrepo->install_and_fetch( $node->{spec}, $node->{abi} ) if $p eq 'xrepo';
                if ( $p eq 'github' ) {
                    require Xeno::Provider::Github;
                    state $github_provider;
                    $github_provider //= Xeno::Provider::Github->new( store => $store );
                    return $github_provider->install( $node->{spec}, abi => $node->{abi} );
                }
                die "Provider '${p}::' installer is not implemented for '$node->{name}'\n";
            }
        );
    }

    method _split_specs_and_opts (@args) {
        my ( @specs, %opts );
        while (@args) {
            my $a = shift @args;
            if ( !ref($a) &&
                defined($a) &&
                $a
                =~ /\A(?:abi|target_abi|host_abi|no_system|dist_dirs|recipe_dirs|repo_dir|pin_roots|with|without|opts|version|provider|components|msvc|external|static|rpath|os|locked|strict|lockfile|skip_test|base_env)\z/
                && @args ) {
                $opts{$a} = shift @args;
            }
            elsif ( ref($a) eq 'HASH' ) {
                %opts = ( %opts, %$a );
            }
            elsif ( ref($a) eq 'ARRAY' ) {
                push @specs, @$a;
            }
            else {
                push @specs, $a;
            }
        }
        return ( \@specs, \%opts );
    }

    sub install ( $first, @rest ) {
        my ( $self,      @args ) = _dispatch( $first, @rest );
        my ( $raw_specs, $opts ) = $self->_split_specs_and_opts(@args);
        my @specs = map {
            my $sp = $_ isa Xeno::Spec ? $_ : Xeno::Spec->parse($_);
            ( $opts->{with} || $opts->{without} || $opts->{opts} || $opts->{version} || $opts->{provider} || $opts->{components} ) ?
                $sp->with_overrides( map { exists $opts->{$_} ? ( $_ => $opts->{$_} ) : () } qw[with without opts version provider components] ) :
                $sp;
        } @$raw_specs;
        die "install() requires at least one spec\n" unless @specs;
        my $resolver = $self->_make_resolver(%$opts);
        my $plan
            = $opts->{locked} ?
            Xeno::Lockfile->read_file( $opts->{lockfile} // 'xeno.lock' )
            ->to_plan( $resolver, strict => exists $opts->{strict} ? $opts->{strict} : true, target_abi => $resolver->target_abi ) :
            $resolver->plan(@specs);
        my $builder = $self->_make_builder(%$opts);
        my $built   = $builder->build_plan( $plan, pin_roots => exists $opts->{pin_roots} ? $opts->{pin_roots} : true );

        # Return combined receipts for each requested root (applying /components slice or default_components)
        my @closures;
        for my $i ( 0 .. $#$raw_specs ) {
            my $rk   = $plan->{roots}[$i];
            my $root = $built->{receipts}{$rk};
            my $sp   = $specs[$i];
            my @dep_receipts = _collect_target_deps( $rk, $plan, $built->{receipts} );
            my $combined     = @dep_receipts ? $root->combine(@dep_receipts) : $root;
            if ( $sp->has_components ) {
                $combined = $combined->for_components( $sp->components );
            }
            elsif ( $combined->has_components ) {
                my @def_comp = ( $plan->{nodes}{$rk}{default_components} // [] )->@*;
                $combined = $combined->for_components(@def_comp) if @def_comp;
            }
            push @closures, $combined;
        }
        return wantarray ? @closures : ( @closures > 1 ? $closures[0]->combine( @closures[ 1 .. $#closures ] ) : $closures[0] );
    }

    sub _collect_target_deps ( $root_key, $plan, $receipts ) {
        my ( %seen, @deps );
        $seen{$root_key} = true;
        my @queue = grep { $_->{role} eq 'target' && !$_->{private} } ( $plan->{nodes}{$root_key}{edges} // [] )->@*;
        while ( my $e = shift @queue ) {
            my $ek = $e->{key};
            next if $seen{$ek}++;
            push @deps, $receipts->{$ek} if defined $receipts->{$ek};
            push @queue, grep { $_->{role} eq 'target' && !$_->{private} } ( $plan->{nodes}{$ek}{edges} // [] )->@*;
        }
        return @deps;
    }

    sub resolve ( $first, @rest ) {
        my ( $self, @args ) = _dispatch( $first, @rest );
        return $self->install( @args, pin_roots => false );
    }

    sub receipt ( $first, @rest ) {
        my ( $self, @args ) = _dispatch( $first, @rest );
        return scalar $self->resolve(@args);
    }

    sub info ( $first, @rest ) {
        my ( $self, @args ) = _dispatch( $first, @rest );
        return scalar $self->receipt(@args);
    }

    sub test ( $first, @rest ) {
        my ( $self, @args )  = _dispatch( $first, @rest );
        my ( $raw_specs, $opts ) = $self->_split_specs_and_opts(@args);
        die "test() requires at least one spec\n" unless @$raw_specs;
        my $resolver = $self->_make_resolver(%$opts);
        my $plan     = $resolver->plan(@$raw_specs);

        # Force recipe-backed nodes to rebuild so their test hooks actually run.
        for my $key ( $plan->{order}->@* ) {
            my $node = $plan->{nodes}{$key};
            $node->{action} = 'build' if $node->{action} eq 'reuse_store' && defined $node->{recipe};
        }
        my $builder = $self->_make_builder(%$opts);
        my $built   = $builder->build_plan(
            $plan,
            pin_roots => exists $opts->{pin_roots} ? $opts->{pin_roots} : true,
            force     => true,
            skip_test => $opts->{skip_test} // false
        );
        my @receipts = map { $built->{receipts}{$_} } $plan->{roots}->@*;
        return wantarray ? @receipts : ( @receipts > 1 ? $receipts[0]->combine( @receipts[ 1 .. $#receipts ] ) : $receipts[0] );
    }

    sub cflags ( $first, @rest ) {
        my ( $self, @args ) = _dispatch( $first, @rest );
        my ( $specs, $opts ) = $self->_split_specs_and_opts(@args);
        my $r = scalar $self->receipt( @$specs, %$opts );
        return $r->cflags_string(%$opts);
    }

    sub libs ( $first, @rest ) {
        my ( $self, @args ) = _dispatch( $first, @rest );
        my ( $specs, $opts ) = $self->_split_specs_and_opts(@args);
        my $r = scalar $self->receipt( @$specs, %$opts );
        return $r->libs_string(%$opts);
    }

    sub ffi_libs ( $first, @rest ) {
        my ( $self, @args ) = _dispatch( $first, @rest );
        my ( $specs, $opts ) = $self->_split_specs_and_opts(@args);
        my $r = scalar $self->receipt( @$specs, %$opts );
        return wantarray ? $r->ffi_libs : $r->primary_shared_lib;
    }

    sub env_for ( $first, @rest ) {
        my ( $self, @args ) = _dispatch( $first, @rest );
        my ( $specs, $opts ) = $self->_split_specs_and_opts(@args);
        my $base = delete $opts->{base_env} // \%ENV;
        die "env_for() requires at least one spec\n" unless @$specs;
        my @receipts = map { scalar $self->receipt( $_, %$opts ) } @$specs;
        my ( $first_r, @rest_r ) = @receipts;
        my $combined = @rest_r ? $first_r->combine(@rest_r) : $first_r;
        my $merged   = $combined->build_env( $base, %$opts );
        my %delta;
        for my $k ( sort keys $merged->%* ) {
            next if exists $base->{$k} && defined( $base->{$k} ) && defined( $merged->{$k} ) && $base->{$k} eq $merged->{$k};
            $delta{$k} = $merged->{$k};
        }
        return ( $combined, $merged, \%delta );
    }

    sub fetch_info ( $first, @rest ) {
        my ( $self, @args ) = _dispatch( $first, @rest );
        my ( $specs, $opts ) = $self->_split_specs_and_opts(@args);
        my $r = scalar $self->receipt( @$specs, %$opts );
        return {
            includedirs => [ $r->include_dirs ],
            linkdirs    => [ $r->lib_dirs ],
            links       => [ $r->libs ],
            defines     => [ $r->defines ]
        };
    }

    sub xs_args ( $first, @rest ) {
        my ( $self, @args )      = _dispatch( $first, @rest );
        my ( $raw_specs, $opts ) = $self->_split_specs_and_opts(@args);
        my $xs_abi    = $opts->{abi} // $opts->{target_abi} // __PACKAGE__->perl_abi;
        my $r         = scalar $self->resolve( @$raw_specs, %$opts, abi => $xs_abi );
        my %proj_opts = map { exists $opts->{$_} ? ( $_ => $opts->{$_} ) : () } qw[msvc external static rpath os];
        $proj_opts{msvc} //= ( $xs_abi->is_windows && !$xs_abi->is_mingw ) ? true : false;
        return $r->xs_args(%proj_opts);
    }

    sub xs_args_from_meta ( $first, @rest ) {
        my ( $self, $meta_path, %opts ) = _dispatch( $first, @rest );
        $meta_path //= Xeno::Meta->find_meta('.') // die "No META.json or MYMETA.json found\n";
        my $meta      = Xeno::Meta->from_file($meta_path) // die "No 'x_xeno' section found in '$meta_path'\n";
        my $xs_abi    = $opts{abi} // $opts{target_abi} // __PACKAGE__->perl_abi;
        my $specs     = $meta->resolve_specs( $xs_abi, host_abi => $self->host_abi );
        my @dist_dirs = ( $meta->base_dir, ( $opts{dist_dirs} ? $opts{dist_dirs}->@* : () ) );
        my @all_specs = ( $specs->{requires}->@*, $specs->{requires_tool}->@* );
        return () unless @all_specs;

        # Tools resolve alongside libs, while xs_args projects target libraries
        my @lib_specs = $specs->{requires}->@*;
        if ( $specs->{requires_tool}->@* ) {
            $self->resolve( $specs->{requires_tool}->@*, %opts, dist_dirs => \@dist_dirs );
        }
        return () unless @lib_specs;
        return $self->xs_args( @lib_specs, %opts, abi => $xs_abi, dist_dirs => \@dist_dirs );
    }

    sub env ( $first, @rest ) {
        my ( $self, @args ) = _dispatch( $first, @rest );
        my $r = scalar $self->receipt(@args);
        return $r->build_env( \%ENV );
    }

    sub activate_env ( $first, @rest ) {
        my ( $self, $target, %opts ) = _dispatch( $first, @rest );
        my $r      = $target isa Xeno::Receipt ? $target : scalar $self->receipt( $target, %opts );
        my $merged = $r->build_env( \%ENV, %opts );
        for my ( $k, $v )( $merged->%* ) {
            $ENV{$k} = $v;
        }
        return $merged;
    }

    sub list ( $first, @rest ) {
        my ( $self, %opts ) = _dispatch( $first, @rest );
        my $name = $opts{name};
        return map { $_->{receipt} } $self->store->list_installed($name);
    }

    sub export_package ( $first, @rest ) {
        my ( $self, $target, $dest, %opts ) = _dispatch( $first, @rest );
        die "export_package() requires a target and destination\n" unless defined $target && defined $dest;
        my $receipt = $target isa Xeno::Receipt ? $target : scalar $self->receipt( $target, %opts );
        return $self->store->export_slot( $receipt, $dest );
    }

    sub import_package ( $first, @rest ) {
        my ( $self, $src, %opts ) = _dispatch( $first, @rest );
        die "import_package() requires a bundle path\n" unless defined $src;
        return $self->store->import_slot( $src, %opts );
    }

    sub update ( $first, @rest ) {
        my ( $self, %opts ) = _dispatch( $first, @rest );
        return $self->repo->update(%opts);
    }

    sub search ( $first, @rest ) {
        my ( $self, $pattern, %opts ) = _dispatch( $first, @rest );
        $pattern //= '';
        return $self->repo->search( $pattern, %opts );
    }
    }
__END__
use v5.40;
use Data::Dump;
use experimental qw[builtin class];
use utf8;
$|++;

package Xeno v0.0.1 {
    use Exporter ();
    our @ISA       = qw[Exporter];
    our @EXPORT_OK = qw[];
    sub import { __PACKAGE__->export_to_level( 1, @_ ) }
    #
    my $DEFAULT_RESOLVER;
    sub resolver($class) { $DEFAULT_RESOLVER //= Xeno::Resolver->new }

    sub set_resolver( $class, $resolver ) {
        die "Expected a Xeno::Resolver\n" unless $resolver isa Xeno::Resolver;
        $DEFAULT_RESOLVER = $resolver;
        $class;
    }

    sub reset_resolver($class) {
        undef $DEFAULT_RESOLVER;
        $class;
    }
    sub install ( $class, $spec, %opts ) { $class->resolver->resolve( $spec, %opts ) }
    sub ensure  ( $class, $spec, %opts ) { $class->install( $spec, %opts ) }

    sub info ( $class, $spec, %opts ) {
        $class->resolver->info( $spec, %opts );
    }

    sub test ( $class, $spec, %opts ) {
        $class->resolver->resolve( $spec, %opts, skip_test => false, force => ( $opts{force} // true ) );
    }

    sub cflags ( $class, $spec, %opts ) {
        my $r = $class->ensure( $spec, %opts );
        return $r->cflags_string(%opts);
    }

    sub libs ( $class, $spec, %opts ) {
        my $r = $class->ensure( $spec, %opts );
        return $r->libs_string(%opts);
    }

    sub ffi_libs ( $class, $spec, %opts ) {
        my $r = $class->ensure( $spec, %opts );
        return wantarray ? $r->ffi_libs : $r->primary_shared_lib;
    }

    sub xs_args ( $class, $spec, %opts ) {
        my $r = $class->ensure( $spec, %opts );
        return $r->xs_args(%opts);
    }
    sub search    ( $class, $pattern = '', %opts ) { $class->resolver->repo->search( $pattern, %opts ) }
    sub list      ( $class, %filter )              { $class->resolver->store->list(%filter) }
    sub update    ( $class, %opts )                { $class->resolver->repo->update(%opts) }
    sub providers ( $class, %opts )                { $class->resolver->list_providers(%opts) }

    sub lock ( $class, $specs, %opts ) {
        my $file     = delete $opts{file} // 'exotic.lock';
        my $existing = ( $opts{merge} && -f $file ) ? Exotic::Lockfile->read_file($file) : undef;
        my $lock     = Exotic::Lockfile->generate( $class->resolver, ( ref($specs) eq 'ARRAY' ? $specs : [$specs] ),
            %opts, ( $existing ? ( existing => $existing ) : () ) );
        $lock->write_file($file) unless $opts{no_write};
        return $lock;
    }

    sub install_locked ( $class, $file = 'exotic.lock', %opts ) {
        my $lock = Exotic::Lockfile->read_file($file);
        return $lock->install( $class->resolver, %opts );
    }

    sub env_for ( $class, $specs, %opts ) {
        my $base      = delete $opts{base_env} // \%ENV;
        my @spec_list = ref($specs) eq 'ARRAY' ? $specs->@* : ($specs);
        die "env_for requires at least one package spec\n" unless @spec_list;
        my @receipts = map { $class->ensure( $_, %opts ) } @spec_list;
        my ( $first, @rest ) = @receipts;
        my $combined = @rest ? $first->combine(@rest) : $first;
        my $merged   = $combined->build_env($base);
        my %delta;

        for my $k ( sort keys $merged->%* ) {
            next if exists $base->{$k} && defined $base->{$k} && defined $merged->{$k} && $base->{$k} eq $merged->{$k};
            $delta{$k} = $merged->{$k};
        }
        return ( $combined, $merged, \%delta );
    }

    sub fetch_info ( $class, $spec, %opts ) {
        my $r = $class->ensure( $spec, %opts );
        { includedirs => [ $r->include_dirs ], linkdirs => [ $r->lib_dirs ], links => [ $r->libs ], defines => [ $r->defines ] };
    }

    sub export_package ( $class, $spec, $dest, %opts ) {
        $class->resolver->store->export_slot( $class->ensure( $spec, %opts ), $dest );
    }

    sub import_package ( $class, $src, %opts ) {
        $class->resolver->store->import_slot( $src, %opts );
    }

    class Xeno::File { }

    class Xeno::Language {
        method check_main($source) {...}
        method load()              {...}
        method xeno ()             {...}
    }

    class Xeno::Language::ascendc : isa(Xeno::Language) { }

    class Xeno::Language::asm : isa(Xeno::Language) { }

    class Xeno::Language::cpp : isa(Xeno::Language) { }

    class Xeno::Language::c : isa(Xeno::Language) { }

    class Xeno::Language::csharp : isa(Xeno::Language) { }

    class Xeno::Language::cuda : isa(Xeno::Language) { }

    class Xeno::Language::dlang : isa(Xeno::Language) { }

    class Xeno::Language::fortran : isa(Xeno::Language) { }

    class Xeno::Language::golang : isa(Xeno::Language) { }

    class Xeno::Language::kotlin : isa(Xeno::Language) { }

    class Xeno::Language::msrc : isa(Xeno::Language) { }

    class Xeno::Language::nim : isa(Xeno::Language) { }

    class Xeno::Language::objcpp : isa(Xeno::Language) { }

    class Xeno::Language::pascal : isa(Xeno::Language) { }

    class Xeno::Language::perl : isa(Xeno::Language) { }

    class Xeno::Language::rust : isa(Xeno::Language) { }

    class Xeno::Language::swift : isa(Xeno::Language) { }

    class Xeno::Language::zig : isa(Xeno::Language) { }
    #

    #
    class Xeno::Tool { }

    class Xeno::Tool::autoconf : isa(Xeno::Tool) { }

    class Xeno::Tool::bazel : isa(Xeno::Tool) { }

    class Xeno::Tool::cmake : isa(Xeno::Tool) { }

    class Xeno::Tool::gn : isa(Xeno::Tool) { }

    class Xeno::Tool::jom : isa(Xeno::Tool) { }

    class Xeno::Tool::make : isa(Xeno::Tool) { }

    class Xeno::Tool::meson : isa(Xeno::Tool) { }

    class Xeno::Tool::msbuild : isa(Xeno::Tool) { }

    class Xeno::Tool::ninja : isa(Xeno::Tool) { }

    class Xeno::Tool::nmake : isa(Xeno::Tool) { }

    class Xeno::Tool::scons : isa(Xeno::Tool) { }

    class Xeno::Tool::xmake : isa(Xeno::Tool) { }

    class Xeno::Source {
        use File::Spec ();
        use HTTP::Tiny;
        #
        field $offline = 0;
        field $os;
        field $tmp;
        field $web : reader = Xeno::Fetch->new;
        #
        method find_package( $pkg, %opt ) {...}
        method install_package($pkg)      {...}
        method search_package($query)     {...}
        #
        field $cmd_runner : param = undef;
        field $bin_path : param : reader = undef;

        method find_bin ($bin) {
            return $bin_path if defined $bin_path && $bin_path ne '';
            #
            my $sep  = $^O eq 'MSWin32' ? ';' : ':';
            my @exts = ('');
            if ( $^O eq 'MSWin32' && $bin !~ /\.[A-Za-z0-9]+\z/ ) {
                my $pathext = $ENV{PATHEXT} // '.COM;.EXE;.BAT;.CMD';
                @exts = ( '', split /;/, $pathext );
            }
            for my $dir ( split /\Q$sep\E/, ( $ENV{PATH} // '' ) ) {
                next unless defined $dir && $dir ne '';
                for my $ext (@exts) {
                    my $p = File::Spec->catfile( $dir, "$bin$ext" );
                    return $p if -f $p && !-d $p && ( -x $p || ( $^O eq 'MSWin32' && $ext ne '' ) );
                }
            }
            return undef;
        }

        method capture (@cmd) {
            if ( ref($cmd_runner) eq 'CODE' ) {
                return $cmd_runner->( 'capture', \@cmd );
            }
            open my $old_err, '>&', \*STDERR;
            open STDERR,      '>',  File::Spec->devnull;
            my $ok = open my $fh, '-|', @cmd;
            open STDERR, '>&', $old_err if $old_err;
            return ( '', -1 ) unless $ok;
            #
            local $/;
            my $out = <$fh> // '';
            close $fh;
            return ( $out, $? >> 8 );
        }
    }

    class Xeno::Source::apt : isa(Xeno::Source) { }

    class Xeno::Source::brew : isa(Xeno::Source) { }

    class Xeno::Source::cargo : isa(Xeno::Source) { }

    class Xeno::Source::clib : isa(Xeno::Source) { }

    class Xeno::Source::cmake : isa(Xeno::Source) { }

    class Xeno::Source::cpan : isa(Xeno::Source) { }

    class Xeno::Source::conan : isa(Xeno::Source) { }

    class Xeno::Source::conda : isa(Xeno::Source) { }

    class Xeno::Source::chogo : isa(Xeno::Source) { }

    class Xeno::Source::dub : isa(Xeno::Source) { }

    class Xeno::Source::github : isa(Xeno::Source) { }

    class Xeno::Source::kotlin : isa(Xeno::Source) { }

    class Xeno::Source::nimble : isa(Xeno::Source) { }

    class Xeno::Source::nix : isa(Xeno::Source) { }

    class Xeno::Source::nuget : isa(Xeno::Source) { }

    class Xeno::Source::pacman : isa(Xeno::Source) { }

    class Xeno::Source::pkg : isa(Xeno::Source) { }

    class Xeno::Source::pkgconfig : isa(Xeno::Source) { }

    class Xeno::Source::portage : isa(Xeno::Source) { }

    class Xeno::Source::scoop : isa(Xeno::Source) { }

    class Xeno::Source::vcpkg : isa(Xeno::Source) { }

    class Xeno::Source::winget : isa(Xeno::Source) { }

    class Xeno::Source::xmake : isa(Xeno::Source) {
        use JSON::PP;
        sub _location() {return}
        field $json = JSON::PP->new->ascii->pretty->allow_nonref;
        #
        # Platform & architecture normalization
        my sub normalize_plat ($p) {
            return undef unless defined $p && $p ne '';
            my $lp = lc trim($p);
            return 'macosx'   if $lp =~ /\A(?:macos|darwin|osx)\z/;
            return 'iphoneos' if $lp =~ /\A(?:ios)\z/;
            return 'windows'  if $lp =~ /\A(?:win32|win64|win)\z/;
            return $lp;
        }
        my sub normalize_arch ($a) {
            return undef unless defined $a && $a ne '';
            my $la = lc trim($a);
            return 'x86_64' if $la =~ /\A(?:x64|amd64)\z/;
            return 'i386'   if $la =~ /\A(?:x86|i686)\z/;
            return 'arm64'  if $la =~ /\A(?:aarch64|arm64-v8a)\z/;
            return 'armv7'  if $la =~ /\A(?:armeabi-v7a|armv7-a|armv7s)\z/;
            return $la;
        }
        my sub arch_matches ( $req_arch, @supported ) {
            my $target = normalize_arch($req_arch);
            for my $cand (@supported) {
                return true if lc($cand) eq lc($req_arch);
                return true if normalize_arch($cand) eq $target;
                return true if $target eq 'arm64' && $cand =~ /arm64/i;
            }
            return false;
        }
        #
        method filter( $pkg, %opts ) {
            return () unless defined $pkg && ref($pkg) eq 'HASH';

            # Clone package hash so we don't mutate cached raw responses
            my $res = {%$pkg};

            # Platform filtering (`plat`)
            my $target_plat = normalize_plat( ref( $opts{plat} ) eq 'HASH' ? $opts{plat}{name} : $opts{plat} );
            if ( defined $target_plat && $target_plat ne '' ) {
                if ( my $platforms = $res->{platforms} ) {
                    if ( ref($platforms) eq 'HASH' && scalar keys %$platforms ) {

                        # Match direct platform key or 'cross'
                        my $matched_key
                            = exists $platforms->{$target_plat}      ? $target_plat :
                            exists $platforms->{ lc( $opts{plat} ) } ? lc( $opts{plat} ) :
                            exists $platforms->{cross}               ? 'cross' :
                            undef;
                        return () unless defined $matched_key;
                        $target_plat = $matched_key;
                    }
                }
                $res->{plat} = $target_plat;
            }
            #
            # Architecture filtering (`arch`)
            if ( defined $opts{arch} && $opts{arch} ne '' ) {
                my $target_arch = $opts{arch};
                if ( my $platforms = $res->{platforms} ) {
                    if ( ref($platforms) eq 'HASH' ) {
                        if ( defined $target_plat && exists $platforms->{$target_plat} ) {
                            my $supported = $platforms->{$target_plat};
                            if ( ref($supported) eq 'ARRAY' ) {
                                return () unless arch_matches( $target_arch, @$supported );
                            }
                        }
                        elsif ( !defined $target_plat ) {

                            # If no platform was specified, ensure arch exists anywhere
                            my @all_archs = map { ref($_) eq 'ARRAY' ? @$_ : () } values %$platforms;
                            return () unless arch_matches( $target_arch, @all_archs );
                        }
                    }
                }
                $res->{arch} = $target_arch;
            }

            # Version constraint (`version`)
            if ( defined $opts{version} && $opts{version} ne '' ) {
                my @candidates = ( $res->{versions} && ref( $res->{versions} ) eq 'ARRAY' ) ? $res->{versions}->@* : ();
                push @candidates, $res->{latest_version} if !@candidates && $res->{latest_version};
                return () unless @candidates;
                try {
                    my $constraint   = Xeno::Version::Constraint->parse( $opts{version} );
                    my $best_version = $constraint->select_best(@candidates);
                    return () unless defined $best_version;    # No versions satisfy the constraint!
                    $res->{version}         = "$best_version";
                    $res->{matched_version} = $best_version;
                }
                catch ($e) {
                    return ()
                };
            }
            else {
                # Fall back to latest available version
                $res->{version} //= $res->{latest_version} // ( $res->{versions} ? $res->{versions}[-1] : undef );
            }

            # System package filtering (`system`)
            if ( $opts{system} ) {
                my $has_extsource = ( $res->{extsources} && ref( $res->{extsources} ) eq 'ARRAY' && @{ $res->{extsources} } > 0 );
                my $has_probe     = ( $opts{links} || $opts{includes} || $opts{linkdirs} || $opts{includedirs} );

                # If system-only is requested, ensure package has extsources or probing metadata
                return () unless $has_extsource || $has_probe;
                $res->{is_system} = true;
            }

            # Configs resolution (`configs`)
            my %resolved_configs;
            if ( my $pkg_configs = $res->{configs} ) {
                if ( ref($pkg_configs) eq 'ARRAY' ) {
                    for my $cfg (@$pkg_configs) {
                        $resolved_configs{ $cfg->{name} } = $cfg->{default} if exists $cfg->{default};
                    }
                }
            }
            if ( defined $opts{configs} && ref( $opts{configs} ) eq 'HASH' ) {
                for my ( $k, $v )( $opts{configs}->%* ) {
                    $resolved_configs{$k} = $v;
                }
            }
            $res->{resolved_configs} = \%resolved_configs;

            # Build mode & context metadata
            $res->{mode}        = $opts{mode} // 'release';
            $res->{source_type} = $res->{is_system} ? 'system' : 'local';
            return $res;
        }

        method find_package( $name, %opts ) {
            try {
                my $file    = $self->web->fetch( 'https://packages.xmake.io/data/packages/' . $name . '.json' );
                my $content = do {
                    open my $fh, '<:encoding(UTF-8)', $file or die "Cannot open file: $!";
                    local $/;    # Sets $/ to undef locally
                    <$fh>;
                };
                warn $content;
                return $self->filter( +{ $json->decode($content)->%*, provider => 'xrepo' }, %opts );
            }
            catch ($e) { }
        }

        method search_package ( $query, %opts ) {
            try {
                my $file    = $self->web->fetch('https://packages.xmake.io/data/index.json');
                my $content = do {
                    open my $fh, '<:encoding(UTF-8)', $file or die "Cannot open file: $!";
                    local $/;    # Sets $/ to undef locally
                    <$fh>;
                };

                # ddx $content;
                my $packages = $json->decode($content);

                # ddx $packages;
                # warn $packages->{count};
                # warn $packages->{generated_at};
                map { $_->{provider} = 'xrepo'; $_ }
                    map { $self->filter( $_, %opts ) }
                    grep { $_->{name} =~ m[$query]i || $_->{description} // '' =~ m[\b${query}\b]i } $packages->{packages}->@*;
            }
            catch ($e) { warn $e }
        }
    }

    class Xeno::Source::yum : isa(Xeno::Source) { }

    class Xeno::Source::zypper : isa(Xeno::Source) { }
}
#
__END__
use Data::Dump;
my $mgr = Xeno::Source::xmake->new;

# 1.0.x does not exist for SDL3 so
my $p1 = $mgr->find_package( 'libsdl3', plat => 'iphoneos', arch => 'arm64', version => '1.0.x' );
ddx $p1;    # undef

# Matching version constraint (^3.4 resolves to 3.4.20)
my $p2 = $mgr->find_package( 'libsdl3', plat => 'iphoneos', arch => 'arm64', version => '^3.4', mode => 'debug' );
ddx $p2->{version};             # "3.4.20"
ddx $p2->{plat};                # "iphoneos"
ddx $p2->{arch};                # "arm64"
ddx $p2->{resolved_configs};    # { wayland => undef, wayland_shared => 1, x11 => 1, x11_shared => 1 }

# Unsupported architecture on iphoneos -> Returns undef
my $p3 = $mgr->find_package(
    'libsdl3',
    plat => 'iphoneos',
    arch => 'riscv64'           # Not in ["arm64", "x86_64"]
);
ddx $p3;                        # undef

#__END__
#ddx Xeno::Source::xmake->new->search_package('sdl');
ddx Xeno::Source::xmake->new->find_package('libsdl3');
ddx Xeno::Source::xmake->new->find_package( 'libsdl3', plat => 'fake' );

# ddx Xeno::Source::xmake->new->find_package('libsdl3fdsa');
#__END__
#
my $term = Xeno::UX->new();
print $term->bold( $term->magenta('=== Xeno Build Engine ===') ) . "\n\n";
#
my $target = $term->ask_string( 'Target Triple', 'x86_64-linux-gnu' );
#
my $is_debug = $term->ask_bool( 'Enable Debug Instrumentation?', false );
#
my $toolchain
    = $term->select( 'Select Compiler Toolchain:', 'LLVM/Clang 18.1 (System Default)', 'GCC 14.1 (System Toolchain)', 'Zig C++ Embedded Toolchain' );
#
my $features = $term->toggle_tree(
    'Configure Features:',
    [   {   id       => 'crypto',
            label    => 'OpenSSL Engine',
            val      => true,
            children => [
                {   id       => 'tls',
                    label    => 'TLS Protocols',
                    val      => true,
                    children => [
                        {   id       => 'tls13',
                            label    => 'TLS 1.3 Ciphers',
                            val      => true,
                            children => [ { id => 'kyber', label => 'Post-Quantum (ML-KEM/Kyber)', val => false } ]
                        },
                        { id => 'tls12', label => 'TLS 1.2 Legacy', val => false }
                    ]
                },
                { id => 'asm', label => 'AVX-512 Assembly Accelerators', val => true }
            ]
        },
        { id => 'zlib', label => 'zlib-ng Fast Compression', val => true }
    ]
);
use Data::Dump;
ddx $features;
#
my $gtk_tree = {
    name        => 'libgtk',
    version     => '3.24.41',
    req_version => '^3.24',
    source      => 'xrepo-official',
    type        => 'local',
    status      => 'install',
    size        => '18.4 MB',
    license     => 'LGPL-2.1',
    deps        => [
        {   name        => 'cairo',
            version     => '1.18.0',
            req_version => '>= 1.16',
            source      => 'xrepo-official',
            type        => 'local',
            status      => 'installed',
            size        => '3.2 MB',
            license     => 'LGPL-2.1',
            deps        => [
                {   name        => 'pixman',
                    version     => '0.42.2',
                    req_version => '>= 0.40',
                    source      => 'system/apt',
                    type        => 'system',
                    status      => 'installed',
                    size        => '640 KB',
                    license     => 'MIT'
                },
                {   name        => 'libpng',
                    version     => '1.6.40',
                    req_version => '>= 1.6',
                    source      => 'xrepo-official',
                    type        => 'local',
                    status      => 'installed',
                    size        => '1.1 MB',
                    license     => 'libpng-2.0'
                }
            ]
        },
        {   name        => 'glib',
            version     => '2.78.3',
            req_version => '>= 2.70',
            source      => 'xrepo-official',
            type        => 'local',
            status      => 'upgrade',
            size        => '9.8 MB',
            license     => 'LGPL-2.1',
            deps        => [
                {   name        => 'pcre2',
                    version     => '10.42',
                    req_version => '>= 10.30',
                    source      => 'system/apt',
                    type        => 'system',
                    status      => 'installed',
                    size        => '1.8 MB',
                    license     => 'BSD-3-Clause'
                }
            ]
        },
        {   name        => 'pango',
            version     => '1.51.0',
            req_version => '>= 1.50',
            source      => 'xrepo-official',
            type        => 'local',
            status      => 'install',
            size        => '4.2 MB',
            license     => 'LGPL-2.1',
            deps        => [
                {   name        => 'harfbuzz',
                    version     => '8.3.0',
                    req_version => '>= 8.0',
                    source      => 'xrepo-official',
                    type        => 'local',
                    status      => 'install',
                    size        => '5.6 MB',
                    license     => 'Old-MIT'
                },
                {   name        => 'fribidi',
                    version     => '1.0.13',
                    req_version => '*',
                    source      => 'system/apt',
                    type        => 'system',
                    status      => 'installed',
                    size        => '120 KB',
                    license     => 'LGPL-2.1'
                }
            ]
        }
    ]
};
say '';
my $proceed = $term->show_deps( $gtk_tree, 1 );
if ( !$proceed ) {
    say $term->red('Build aborted by user.');
    exit 0;
}
#
say $term->bold( $term->cyan('Starting Download & Build Pipeline...') );
$term->task_add( 'pango',    'pango 1.51.0' );
$term->task_add( 'harfbuzz', 'harfbuzz 8.3.0' );
$term->task_add( 'glib',     'glib 2.78.3' );
for my $tick ( 1 .. 45 ) {
    if ( $tick == 1 ) {
        $term->task_update( 'harfbuzz', 'run', '[fetching mirror]' );
        $term->task_log('GET https://repo.xmake.io/pkg/harfbuzz-8.3.0.tar.xz');
    }
    if ( $tick == 15 ) {
        $term->task_update( 'harfbuzz', 'run', '[compiling]' );
        $term->task_update( 'glib',     'run', '[linking]' );
        $term->task_log('CC src/hb-ot-layout.cc -O3 -march=native');
    }
    if ( $tick == 30 ) {
        $term->task_update( 'harfbuzz', 'pass', 'cached' );
        $term->task_update( 'pango',    'run',  '[mesonic build]' );
        $term->task_log('AR libharfbuzz.a');
        $term->task_log('CC pango/pango-layout.c -fPIC');
    }
    if ( $tick == 42 ) {
        $term->task_update( 'glib',  'pass', 'done (1.2s)' );
        $term->task_update( 'pango', 'pass', 'done (0.8s)' );
        $term->task_log("Artifacts generated in ./build/$target/");
    }
    $term->task_render();
    select undef, undef, undef, 0.05;
}
$term->task_finish();
#
print $term->green( $term->bold( $term->sym('pass_icon') . ' Success:' ) ) . ' Target environment ready for ' . $target;
