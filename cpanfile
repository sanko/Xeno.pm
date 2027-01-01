requires 'Data::Dump';
requires 'perl', 'v5.40.0';
recommends 'Affix';
recommends 'Dist::Build', '0.028';
recommends 'IO::Socket::SSL';
on configure => sub {
    requires 'Dist::Build', '0.028';
    requires 'perl',        'v5.40.0';
};
on test => sub {
    requires 'Affix';
    requires 'Test2::V1';
};
