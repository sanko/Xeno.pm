use v5.40;
use experimental qw[builtin];

package xenofile v0.0.1 {
    use feature;
    use strict;
    use warnings;
    use Xeno::Recipe;

    sub import ( $class, @args ) {
        strict->import;
        warnings->import;
        feature->import(':5.40');
        experimental->import('builtin');
        return;
    }

    # Optional convenience delegates if someone calls xenofile->load_file(...)
    sub load_file   ( $class, $path ) { return Xeno::Recipe->load_file($path) }
    sub find_recipe ( $class, @args ) { return Xeno::Recipe->find_recipe(@args) }
};
1;
