This is a compiler for Quad programming language. After successful compilation you should see a .qud file with three address code.
To run the project use:

bison -d parser.y
flex lexer.lex
gcc lex.yy.c parser.tab.c cpq.c -o cpq
./cpq input.ou