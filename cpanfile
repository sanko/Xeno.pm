requires 'Data::Dump';
on configure => sub {
    requires 'Module::Build::Tiny', '0.034';
    requires 'perl',                'v5.40.0';
};
on test => sub {
    requires 'Test2::V1';
    recommends 'Affix';
};
