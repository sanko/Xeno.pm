package tmp_evaldie;
sub import { eval { require No::Such::Module; 1 } or return; }
1;
