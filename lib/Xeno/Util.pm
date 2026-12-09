use v5.40;
use experimental qw[builtin];

package Xeno::Util v0.0.1 {
    use Encode         qw[encode FB_CROAK];
    use Exporter       qw[import];
    use File::Basename qw[dirname];
    use File::Path     qw[make_path];
    use JSON::PP       ();
    our %EXPORT_TAGS = (
        flags    => [qw[is_windows_os quote_flag]],
        file     => [qw[ensure_dir ensure_parent_dir read_bytes write_bytes read_text write_text]],
        json     => [qw[json_codec encode_json decode_json read_json write_json]],
        list     => [qw[dedup_first dedup_last]],
        equality => [qw[values_equal]]
    );
    {
        my %seen;
        push @{ $EXPORT_TAGS{all} }, grep { !$seen{$_}++ } @{ $EXPORT_TAGS{$_} } for keys %EXPORT_TAGS;
    }
    #
    our @EXPORT_OK = sort @{ $EXPORT_TAGS{all} };
    #
    my $TMP_SEQ = 0;

    sub is_windows_os ( $os = $^O ) {
        return false unless defined $os;
        return lc($os) =~ /\A(?:mswin32|windows|win32|win64)\z/;
    }

    sub values_equal ( $a, $b ) {
        return true                 if !defined($a) && !defined($b);
        return false                if !defined($a)         || !defined($b);
        return ( !!$a ) == ( !!$b ) if builtin::is_bool($a) || builtin::is_bool($b);
        return "$a" eq "$b";
    }

    sub dedup_first (@items) {
        my %seen;
        return grep { defined $_ && $_ ne '' && !$seen{$_}++ } @items;
    }

    sub dedup_last (@items) {
        my %seen;
        return reverse grep { defined $_ && $_ ne '' && !$seen{$_}++ } reverse @items;
    }

    sub quote_flag ($flag) {
        return '' unless defined $flag;
        return $flag unless $flag =~ /[\s"]/;
        my $escaped = $flag =~ s/"/\\"/gr;
        return qq{"$escaped"};
    }

    sub ensure_dir ($dir) {
        die "Directory path must be non-empty\n" unless defined $dir && $dir =~ /\S/;
        die "Path '$dir' exists and is not a directory\n" if -e $dir && !-d $dir;
        make_path($dir)                           unless -d $dir;
        die "Failed to create directory '$dir'\n" unless -d $dir;
        return $dir;
    }

    sub ensure_parent_dir ($path) {
        die "File path must be non-empty\n" unless defined $path && $path =~ /\S/;
        my $dir = dirname($path);
        ensure_dir($dir) if defined $dir && $dir ne '' && $dir ne '.';
        return $dir;
    }

    sub read_bytes ($path) {
        die "File path must be non-empty\n" unless defined $path && $path =~ /\S/;
        open my $fh, '<:raw', $path or die "Failed to open '$path' for reading: $!\n";
        local $/;
        my $bytes = <$fh> // '';
        close $fh or die "Failed to close '$path': $!\n";
        return $bytes;
    }

    sub write_bytes ( $path, $bytes ) {
        ensure_parent_dir($path);
        my $tmp = "$path.tmp.$$." . ( ++$TMP_SEQ );
        eval {
            open my $fh, '>:raw', $tmp or die "Failed to open '$tmp' for writing: $!\n";
            print {$fh} ( $bytes // '' ) or die "Failed to write '$tmp': $!\n";
            close $fh                    or die "Failed to close '$tmp': $!\n";
            rename $tmp, $path or die "Failed to move '$tmp' to '$path': $!\n";
            1;
        } or
            do {
            my $err = $@ || "Failed to write '$path'\n";
            unlink $tmp if -e $tmp;
            die $err;
            };
        return $path;
    }

    sub read_text ($path) {
        die "File path must be non-empty\n" unless defined $path && $path =~ /\S/;
        open my $fh, '<:encoding(UTF-8)', $path or die "Failed to open '$path' for reading: $!\n";
        local $/;
        my $text = <$fh> // '';
        close $fh or die "Failed to close '$path': $!\n";
        return $text;
    }

    sub write_text ( $path, $text ) {
        my $bytes = encode( 'UTF-8', ( $text // '' ), FB_CROAK );
        return write_bytes( $path, $bytes );
    }

    sub json_codec (%opts) {
        my $pretty    = ( $opts{pretty}    // false ) ? 1 : 0;
        my $utf8      = ( $opts{utf8}      // true )  ? 1 : 0;
        my $canonical = ( $opts{canonical} // true )  ? 1 : 0;
        my $key       = "$utf8:$canonical:$pretty";
        state %cache;
        return $cache{$key} if defined $cache{$key};
        my $codec = JSON::PP->new->utf8($utf8)->canonical($canonical)->core_bools(1);
        $codec->pretty(1)->indent_length(2) if $pretty;
        return $cache{$key} = $codec;
    }

    sub encode_json ( $data, %opts ) {
        return json_codec(%opts)->encode($data);
    }

    sub decode_json ( $json, %opts ) {
        die "JSON input must be a non-empty string\n" unless defined $json && $json =~ /\S/;
        return json_codec(%opts)->decode($json);
    }

    sub read_json ( $path, %opts ) {
        return decode_json( read_bytes($path), %opts, utf8 => true );
    }

    sub write_json ( $path, $data, %opts ) {
        my $pretty = exists $opts{pretty} ? $opts{pretty} : true;
        return write_bytes( $path, encode_json( $data, %opts, utf8 => true, pretty => $pretty ) );
    }
};
1
