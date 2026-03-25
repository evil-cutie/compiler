%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h> 
#include "parser.tab.h"

enum {
  SUM = 1, SUB, MUL, DIV, SMLR_THN, GRTR_THN, SMLR_EQ, GRTR_EQ, EQLS, N_EQLS,
  CAST_TO_INT, CAST_TO_FLOAT
};

static char *copy_str(const char *source) {
    int size = strlen(source) + 1;
    char *dest = (char *)malloc(size);
    if (!dest) {
        fprintf(stderr, "Out of memory\n");
        exit(1);
    }
    memcpy(dest, source, size);
    return dest;
}

extern int error_count;
%}

%option noyywrap
%option yylineno

/* exclusive start conditions -- deal with comments */
%x STAR_COMMENT

%%

  /* KEYWORDS */
"break"    { return BREAK; }
"case"     { return CASE; }
"default"  { return DEFAULT; }
"else"     { return ELSE; }
"float"    { return FLOAT; }
"if"       { return IF; }
"input"    { return INPUT; }
"int"      { return INT; }
"output"   { return OUTPUT; }
"switch"   { return SWITCH; }
"while"    { return WHILE; }

  /* SYMBOLS */
"("  { return '('; }
")"  { return ')'; }
"{"  { return '{'; }
"}"  { return '}'; }
","  { return ','; }
":"  { return ':'; }
";"  { return ';'; }
"="  { return '='; }

  /* OPERATORS */
"=="                          { yylval.ival = EQLS; return RELOP; }
"!="                          { yylval.ival = N_EQLS; return RELOP; }
"<"                           { yylval.ival = SMLR_THN; return RELOP; }
">"                           { yylval.ival = GRTR_THN; return RELOP; }
">="                          { yylval.ival = GRTR_EQ; return RELOP; }
"<="                          { yylval.ival = SMLR_EQ; return RELOP; }
"+"                           { yylval.ival = SUM; return ADDOP; }
"-"                           { yylval.ival = SUB; return ADDOP; }
"/"                           { yylval.ival = DIV; return MULOP; }
"*"                           { yylval.ival = MUL; return MULOP; }
"||"                          { return OR; }
"&&"                          { return AND; }
"!"                           { return NOT; }
"cast<<float>>"               { yylval.ival = CAST_TO_FLOAT; return CAST; }
"cast<<int>>"                 { yylval.ival = CAST_TO_INT; return CAST; }

  /* STRING */
[a-zA-Z][a-zA-Z0-9]*    { yylval.id = copy_str(yytext); return ID; }
[0-9]+                  { yylval.ival = atoi(yytext); return INUM;}
[0-9]+\.[0-9]*          { yylval.fval = atof(yytext); return FNUM; }
[\t\r\n ]+              { /* skip white space and newlines automatically */ }

  /* COMMENTS */
"/*"                   { BEGIN(STAR_COMMENT); }
<STAR_COMMENT>{
[^*\n]+                { /* skip chars in comment */ }
"*"+"/"                { BEGIN(INITIAL); }
\n                     { /* yylineno handles the count automatically */ }
"*"+                   { /* skip  '*' */ } 
<<EOF>>                { fprintf(stderr, "line %d: unterminated comment before EOF\n", yylineno); yyterminate(); }
}

.                      { fprintf (stderr, "Lexical Error: unrecognized token %c at line line: %d\n", yytext[0], yylineno); error_count++;}
                             
%%