use v5.40;
use experimental qw[class builtin];
#
class Xeno::Alien v0.0.1 {
    use builtin qw[blessed];
    use Xeno ();
    #
    field $spec : param : reader;
    field $xeno : param : reader = undef;
    field $abi  : param : reader = undef;
    field $receipt = undef;
    #
    ADJUST {
        $xeno //= Xeno->default;
        $abi  //= $xeno->perl_abi;
        die "Xeno::Alien requires 'spec'\n" unless defined $spec && "$spec" ne '';
    }

    # Subclasses override xeno_spec() (and optionally xeno_instance() / xeno_abi())
    sub xeno_spec     ($class) { die "$class must override xeno_spec()\n" }
    sub xeno_instance ($class) { Xeno->default }
    sub xeno_abi      ($class) { $class->xeno_instance->perl_abi }

    sub for ( $class, $spec, %opts ) {
        return $class->new( spec => $spec, %opts );
    }

    sub _self_or_new ($inv) {
        return $inv if blessed($inv) && $inv isa Xeno::Alien;
        state %by_class;
        return $by_class{$inv} //= $inv->new( spec => $inv->xeno_spec, xeno => $inv->xeno_instance, abi => $inv->xeno_abi );
    }

    method _resolve () {
        return $receipt //= scalar $xeno->resolve( $spec, abi => $abi );
    }

    method _proj_opts (%extra) {
        my $msvc = ( $abi->is_windows && !$abi->is_mingw ) ? true : false;
        return ( msvc => $msvc, os => $abi->os, %extra );
    }
    sub receipt      ($inv) { _self_or_new($inv)->_resolve }
    sub version      ($inv) { _self_or_new($inv)->_resolve->version }
    sub dist_dir     ($inv) { _self_or_new($inv)->_resolve->prefix }
    sub install_type ($inv) { _self_or_new($inv)->_resolve->source eq 'sandbox' ? 'share' : 'system' }
    sub is_system    ($inv) { _self_or_new($inv)->_resolve->source eq 'system' }
    sub is_share     ($inv) { _self_or_new($inv)->_resolve->source eq 'sandbox' }

    sub cflags ($inv) {
        my $s = _self_or_new($inv);
        return $s->_resolve->cflags_string( $s->_proj_opts );
    }

    sub cflags_static ($inv) {
        my $s = _self_or_new($inv);
        return $s->_resolve->cflags_string( $s->_proj_opts );
    }

    sub libs ($inv) {
        my $s = _self_or_new($inv);
        return $s->_resolve->libs_string( $s->_proj_opts );
    }

    sub libs_static ($inv) {
        my $s = _self_or_new($inv);
        return $s->_resolve->libs_string( $s->_proj_opts( static => true ) );
    }
    sub dynamic_libs ($inv) { _self_or_new($inv)->_resolve->ffi_libs }
    sub bin_dir      ($inv) { _self_or_new($inv)->_resolve->bin_dirs }

    sub xs_args ( $inv, %opts ) {
        my $s = _self_or_new($inv);
        return $s->_resolve->xs_args( $s->_proj_opts(%opts) );
    }

    sub mb_args ( $inv, %opts ) {
        my $s = _self_or_new($inv);
        return $s->_resolve->mb_args( $s->_proj_opts(%opts) );
    }

    sub activate_env ($inv) {
        my $s = _self_or_new($inv);
        return $s->xeno->activate_env( $s->_resolve );
    }

    # Inline::C / Inline::CPP compatibility (`use Inline C => Config => with => 'Alien::Foo'`)
    sub Inline ( $inv, $lang = 'C' ) {
        my $s = _self_or_new($inv);
        my $r = $s->_resolve;
        return { INC => $r->cflags_string( $s->_proj_opts ), LIBS => $r->libs_string( $s->_proj_opts ) };
    }
};
#
1;
