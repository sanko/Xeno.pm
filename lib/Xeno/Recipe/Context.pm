use v5.40;
use experimental qw[class builtin];
#
class Xeno::Recipe::Context v0.0.1 {
    use Xeno::ABI;
    use Xeno::Spec;
    #
    field $abi              : param : reader;
    field $host_abi         : param : reader = undef;
    field $version          : param : reader = undef;
    field $options          : param = {};
    field $explicit_options : param = {};
    field $requires      = [];
    field $requires_tool = [];
    field $recommends    = [];
    field $conflicts     = [];
    field $cflags        = [];
    field $defines       = [];
    field $ldflags       = [];
    field $frameworks    = [];
    field $libs          = [];
    #
    ADJUST {
        $host_abi //= Xeno::ABI->host_abi;
        die "Context 'abi' must be a Xeno::ABI\n"             unless $abi isa Xeno::ABI;
        die "Context 'host_abi' must be a Xeno::ABI\n"        unless $host_abi isa Xeno::ABI;
        die "Context 'options' must be a HASH ref\n"          unless ref($options) eq 'HASH';
        die "Context 'explicit_options' must be a HASH ref\n" unless ref($explicit_options) eq 'HASH';
        $options          = { $options->%* };
        $explicit_options = { $explicit_options->%* };
    }
    method plat () { $abi->os }
    method arch () { $abi->arch }
    method is_plat (@p) { $abi->is_plat(@p) }
    method is_arch (@a) { $abi->is_arch(@a) }
    method is_cross ()   { $abi->is_cross($host_abi) }
    method is_windows () { $abi->is_windows }
    method is_apple ()   { $abi->is_apple }
    method is_bsd ()     { $abi->is_bsd }
    method is_posix ()   { $abi->is_posix }
    method is_mingw ()   { $abi->is_mingw }
    method is_sunos ()   { $abi->is_sunos }
    method is_shared ()  { $abi->is_shared }
    method is_static ()  { $abi->is_static }
    method is_termux ()  { $abi->is_termux }

    method is_debug () {
        my $m = lc( $options->{mode} // $options->{build_type} // '' );
        return $m eq 'debug' || ( $options->{debug} ? true : false );
    }
    method options ()          { +{ $options->%* } }
    method explicit_options () { +{ $explicit_options->%* } }
    method option     ($k)       { $options->{$k} }
    method set_option ( $k, $v ) { $options->{$k} = $v; $explicit_options->{$k} = true; }
    method requires ()      { $requires->@* }
    method requires_tool () { $requires_tool->@* }
    method recommends ()    { $recommends->@* }
    method conflicts ()     { $conflicts->@* }
    method cflags ()        { $cflags->@* }
    method defines ()       { $defines->@* }
    method ldflags ()       { $ldflags->@* }
    method frameworks ()    { $frameworks->@* }
    method libs ()          { $libs->@* }

    method add_requires (@specs) {
        push @$requires, map { $_ isa Xeno::Spec ? $_ : Xeno::Spec->parse($_) } @specs;
    }

    method add_requires_tool (@specs) {
        push @$requires_tool, map { $_ isa Xeno::Spec ? $_ : Xeno::Spec->parse($_) } @specs;
    }

    method add_recommends (@specs) {
        push @$recommends, map { $_ isa Xeno::Spec ? $_ : Xeno::Spec->parse($_) } @specs;
    }

    method add_conflicts (@specs) {
        push @$conflicts, map { $_ isa Xeno::Spec ? $_ : Xeno::Spec->parse($_) } @specs;
    }
    method add_cflags     (@v) { push @$cflags,     @v; }
    method add_defines    (@v) { push @$defines,    @v; }
    method add_ldflags    (@v) { push @$ldflags,    @v; }
    method add_frameworks (@v) { push @$frameworks, @v; }
    method add_libs       (@v) { push @$libs,       @v; }
};
#
1;
