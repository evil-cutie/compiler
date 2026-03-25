/* --- 1. Parser Setup and Union --- */
%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

extern int yylex();
extern int yylineno;
void yyerror(const char *s);

// External functions you will need to implement:
int get_type(char* id); // Retrieves type from your symbol table (0 for INT, 1 for FLOAT)
char* new_temp(int type); // Generates temporary variables like _t1, _t2 for Quad

/* Backpatching function declarations */
int makelist(int index);
int merge(int list1, int list2);
void backpatch(int list, int instruction_index);

extern int next_instr; /* Global counter for the next Quad instruction line */

/* Function prototypes for functions defined in cpq.c */
void emit(char* op, char* a1, char* a2, char* a3);
int lookup_symbol(char* name);
void add_to_symbol_table(char* name, int type);

/* External variables defined in cpq.c */
extern char* switch_val;
extern int error_count;

/* We also need the Quad struct definition so the parser understands the 'program' array */
typedef struct {
    char op[10];
    char arg1[20], arg2[20], arg3[20];
    int target; 
} Quad;
extern Quad program[];
%}

%union {
    int ival;
    float fval;
    char* id;
    struct {
        char* place; // The variable or temp holding the value
        int type;    // 0 for INT, 1 for FLOAT
    } expr_val;
    // For backpatching boolean expressions and control flow:
    struct {
        int truelist;
        int falselist;
        int nextlist;
        int breaklist; /* For tracking break statements inside loops/switches */
    } stmt_val;
    int type_val; // 0 for INT, 1 for FLOAT
    struct node {
        char* name;
        struct node* next;
    } *id_list;
}

%define parse.error verbose /* error messages */

/* --- 2. Tokens and Types --- */
%token <id> ID
%token <ival> INUM CAST RELOP ADDOP MULOP 
%token <fval> FNUM
%token INT FLOAT IF ELSE WHILE SWITCH CASE DEFAULT BREAK INPUT OUTPUT OR AND NOT

%type <type_val> type
%type <id_list> idlist
%type <expr_val> expression term factor
%type <stmt_val> boolexpr boolterm boolfactor
%type <stmt_val> stmt if_stmt while_stmt switch_stmt stmt_block stmtlist break_stmt caselist
%type <ival> M N /* Markers return instruction numbers for backpatching */

%start program
%%

/* --- 3. Base Grammar Rules --- */

program: declarations stmt_block {
    /* Backpatch the final list of statements to the HALT instruction */
    backpatch($2.nextlist, next_instr); 
    emit("HALT", NULL, NULL, NULL); /* Mandatory last instruction */
}
;

declarations: declarations declaration 
            | /* epsilon */ 
            ;

declaration: idlist ':' type ';' {
    struct node* current = $1;
    while (current != NULL) {
        /* Semantic Check: Ensure each variable is defined only once  */
        if (lookup_symbol(current->name) != -1) {
            fprintf(stderr, "Semantic Error: Variable '%s' already defined at line: %d\n", 
                    current->name, yylineno);
            error_count++;
        } else {
            add_to_symbol_table(current->name, $3); 
        }
        
        struct node* temp = current;
        current = current->next;
        free(temp); // Clean up the temporary list node
    }
}
| error ';' { 
    /* This tells Bison to skip the bad line until it finds a semicolon */
    yyerrok; 
}
;

type: INT   { $$ = 0; }
    | FLOAT { $$ = 1; }
    ;

idlist: idlist ',' ID {
    struct node* newNode = malloc(sizeof(struct node));
    newNode->name = $3;
    newNode->next = $1;
    $$ = newNode;
}
| ID {
    struct node* newNode = malloc(sizeof(struct node));
    newNode->name = $1;
    newNode->next = NULL;
    $$ = newNode;
}
;

/* --- 4. Backpatching Markers --- */
/* M saves the current instruction line number before evaluating the next block */
M: /* empty */ { 
    $$ = next_instr; 
}
;

/* N creates an unconditional jump to skip the 'else' block and returns its list */
N: /* empty */ { 
    $$ = makelist(next_instr); 
    emit("JUMP", NULL, NULL, NULL);
}
;

/* --- 5. Boolean Expressions --- */
boolexpr: boolexpr OR M boolterm {
    backpatch($1.falselist, $3);
    $$.truelist = merge($1.truelist, $4.truelist);
    $$.falselist = $4.falselist;
}
| boolterm {
    $$ = $1;
}
;

boolterm: boolterm AND M boolfactor {
    backpatch($1.truelist, $3);
    $$.truelist = $4.truelist;
    $$.falselist = merge($1.falselist, $4.falselist);
}
| boolfactor {
    $$ = $1;
}
;

boolfactor: NOT '(' boolexpr ')' {
    $$.truelist = $3.falselist;
    $$.falselist = $3.truelist;
}
| expression RELOP expression {
    /* Relational operations calculate 1 for True, 0 for False */
    int type = ($1.type == 1 || $3.type == 1) ? 1 : 0;
    char* temp = new_temp(0);
    char* op1 = $1.place;
    char* op2 = $3.place;

    if ($1.type == 0 && $3.type == 1) {
        op1 = new_temp(1);
        emit("ITOR", op1, $1.place, NULL);
    } else if ($1.type == 1 && $3.type == 0) {
        op2 = new_temp(1);
        emit("ITOR", op2, $3.place, NULL);
    }

    /* Map $2 to Opcode */
    char* opcode;
    if (type == 0) { // INT
        if ($2 == 9) opcode = "IEQL";      // Using enum values from your lexer
        else if ($2 == 10) opcode = "INQL";
        else if ($2 == 5) opcode = "ILSS";
        else if ($2 == 6) opcode = "IGRT";
        else if ($2 == 7) opcode = "ISMLR_EQ"; // Adjust names to match your enum
        else opcode = "IGRT_EQ";
    } else { // FLOAT
        if ($2 == 9) opcode = "REQL";
        else if ($2 == 10) opcode = "RNOL";
        else if ($2 == 5) opcode = "RLSS";
        else opcode = "RGRT";
    }

    emit(opcode, temp, op1, op2);

    $$.falselist = makelist(next_instr);
    emit("JMPZ", temp, NULL, NULL);
    
    $$.truelist = 0;
}
;

/* --- 6. Control Flow Statements --- */
assignment_stmt: ID '=' expression ';' {
    int id_type = get_type($1);
    
    /* Rule: Assignment is legal if types match or if left side is float */
    if (id_type == $3.type) {
        if (id_type == 0) {
            emit("IASN", $1, $3.place, NULL);
        } else {
            emit("RASN", $1, $3.place, NULL);
        }
    } 
    else if (id_type == 1 && $3.type == 0) {
        /* Rule: int to float assignment requires implicit conversion */
        char* temp = new_temp(1);
        emit("ITOR", temp, $3.place, NULL);
        emit("RASN", $1, temp, NULL);
    } 
    else {
        /* Rule: float to int without explicit cast is a semantic error */
        fprintf(stderr, "Semantic Error: Type mismatch at line: %d. Cannot assign float to int.\n", yylineno);
        error_count++;
    }
}
;

input_stmt: INPUT '(' ID ')' ';' {
    int id_type = get_type($3);
    
    if (id_type == 0) {
        emit("IINP", $3, NULL, NULL);
    } else {
        emit("RINP", $3, NULL, NULL);
    }
}
;

output_stmt: OUTPUT '(' expression ')' ';' {
    if ($3.type == 0) emit("IPRT", $3.place, NULL, NULL);
    else emit("RPRT", $3.place, NULL, NULL);
}
;

if_stmt: IF '(' boolexpr ')' M stmt N ELSE M stmt {
    /* Indices: $1=IF, $2='(', $3=boolexpr, $4=')', $5=M, $6=stmt, $7=N, $8=ELSE, $9=M, $10=stmt */
    backpatch($3.truelist, $5);
    backpatch($3.falselist, $9);
    $$.nextlist = merge($6.nextlist, merge($7, $10.nextlist));
    $$.breaklist = merge($6.breaklist, $10.breaklist);
}
;

while_stmt: WHILE M '(' boolexpr ')' M stmt {
    /* Indices: $1=WHILE, $2=M, $3='(', $4=boolexpr, $5=')', $6=M, $7=stmt */
    backpatch($4.truelist, $6);
    backpatch($7.nextlist, $2); /* Loop back to evaluation */
    
    emit("JUMP", NULL, NULL, NULL); /* Unconditional jump back to M */
    program[next_instr-1].target = $2; // Manually set target to M marker
    
    $$.nextlist = $4.falselist;
    /* Break statements inside while loops jump to the nextlist */
    backpatch($7.breaklist, next_instr); 
}
;

break_stmt: BREAK ';' {
    /* A break is an unconditional jump out of a switch or while */
    $$.breaklist = makelist(next_instr);
    emit("JUMP", NULL, NULL, NULL);
}
;

switch_stmt: SWITCH '(' expression ')' {
    /* Save the expression result so cases can compare against it */
    switch_val = $3.place; 
} '{' caselist DEFAULT ':' stmtlist '}' {
    backpatch($7.breaklist, next_instr);
    backpatch($10.breaklist, next_instr);
    $$.nextlist = 0;
}
;

caselist: caselist CASE INUM ':' M stmtlist {
    /* switch_val is a global temp holding the switch(expression) result */
    char* cond_temp = new_temp(0);
    char val[20];
    sprintf(val, "%d", $3); // Convert INUM to string
    emit("IEQL", cond_temp, switch_val, val);
    
    /* If they are NOT equal, jump to the next case (falselist) */
    /* If they ARE equal, fall through to M ($5) */
    int jump_to_next = next_instr;
    emit("JMPZ", cond_temp, NULL, NULL);
    
    backpatch(makelist(jump_to_next), next_instr);
    $$.breaklist = merge($1.breaklist, $6.breaklist);
}
| /* epsilon */ {
    $$.breaklist = 0;
}
;

/* --- 7. Statement Blocks --- */
stmt_block: '{' stmtlist '}' { 
    $$ = $2; 
}
;

stmtlist: stmtlist M stmt {
    backpatch($1.nextlist, $2);
    $$.nextlist = $3.nextlist;
    $$.breaklist = merge($1.breaklist, $3.breaklist);
}
| /* epsilon */ {
    $$.nextlist = 0;
    $$.breaklist = 0;
}
;

stmt: assignment_stmt { $$.nextlist = 0; $$.breaklist = 0; }
    | input_stmt      { $$.nextlist = 0; $$.breaklist = 0; }
    | output_stmt     { $$.nextlist = 0; $$.breaklist = 0; }
    | if_stmt
    | while_stmt
    | switch_stmt
    | break_stmt
    | stmt_block      { $$ = $1; }
    | error ';'       { yyerrok; }
    ;

/* --- 8. Expressions and Terms --- */
expression: expression ADDOP term {
    /* Determine result type: float if either operand is float */
    $$.type = ($1.type == 1 || $3.type == 1) ? 1 : 0;
    $$.place = new_temp($$.type);

    char *op1 = $1.place, *op2 = $3.place;

    /* Perform implicit casting: convert int to float if necessary */
    if ($1.type == 0 && $$.type == 1) {
        op1 = new_temp(1);
        emit("ITOR", op1, $1.place, NULL);
    } else if ($3.type == 0 && $$.type == 1) {
        op2 = new_temp(1);
        emit("ITOR", op2, $3.place, NULL);
    }

    /* Emit the correct Quad opcode based on type and ADDOP value */
    if ($$.type == 0) {
        /* Integer Opcodes: IADD (1) or ISUB (2) */
        emit(($2 == 1 ? "IADD" : "ISUB"), $$.place, op1, op2);
    } else {
        /* Real Opcodes: RADD (1) or RSUB (2) */
        emit(($2 == 1 ? "RADD" : "RSUB"), $$.place, op1, op2);
    }
}
| term { $$ = $1; }
;

term: term MULOP factor {
    $$.type = ($1.type == 1 || $3.type == 1) ? 1 : 0;
    $$.place = new_temp($$.type);

    char *op1 = $1.place, *op2 = $3.place;
    if ($1.type == 0 && $$.type == 1) {
        op1 = new_temp(1);
        emit("ITOR", op1, $1.place, NULL);
    } else if ($3.type == 0 && $$.type == 1) {
        op2 = new_temp(1);
        emit("ITOR", op2, $3.place, NULL);
    }

    if ($$.type == 0) {
        /* Note: Integer division gives an integer quotient */
        emit(($2 == 3 ? "IMLT" : "IDIV"), $$.place, op1, op2);
    } else {
        emit(($2 == 3 ? "RMLT" : "RDIV"), $$.place, op1, op2);
    }
}
| factor { $$ = $1; }
;

factor: '(' expression ')' { $$ = $2; }
| CAST '(' expression ')' {
    /* $1 is the cast type (INT=11, FLOAT=12) from Lexer enum */
    if ($1 == 12 && $3.type == 0) { // cast<<float>> an int
        $$.type = 1;
        $$.place = new_temp(1);
        emit("ITOR", $$.place, $3.place, NULL);
    } else if ($1 == 11 && $3.type == 1) { // cast<<int>> a float
        $$.type = 0;
        $$.place = new_temp(0);
        emit("RTOI", $$.place, $3.place, NULL);
    } else {
        $$ = $3; // Already the correct type
    }
}
| ID {
    $$.type = get_type($1);
    if ($$.type == -1) {
        fprintf(stderr, "Semantic Error: Variable '%s' not declared at line: %d\n", $1, yylineno);
        error_count++;
        $$.type = 0;
    }
    $$.place = strdup($1);
}
| INUM {
    $$.type = 0;
    $$.place = new_temp(0);
    char val[20];
    sprintf(val, "%d", $1);
    emit("IASN", $$.place, val, NULL); 
}
| FNUM {
    $$.type = 1;
    $$.place = new_temp(1);
    char val[20];
    sprintf(val, "%f", $1);
    emit("RASN", $$.place, val, NULL); 
}
;

%%

/* --- 9. Error Handling --- */
void yyerror(const char *s) {
    fprintf(stderr, "Syntax Error: %s at line: %d\n", s, yylineno);
    error_count++; // Set this flag so main() knows not to write the file
}