This is a compiler for CPL (Computer Programming Language). It compiles CPL to a three address code language QUAD. After a successful compilation of CPL program file (in this example input.ou) you should see a .qud file.
To run the project use:

bison -d parser.y
flex lexer.lex
gcc lex.yy.c parser.tab.c cpq.c -o cpq
./cpq input.ou
