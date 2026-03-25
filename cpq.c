#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MAX_INSTR 5000
#define HASH_SIZE 211

// --- Symbol Table (Hash Table) ---
typedef struct Symbol {
    char* name;
    int type; // 0 for INT, 1 for FLOAT
    struct Symbol* next;
} Symbol;

Symbol* hash_table[HASH_SIZE];
char* switch_val = NULL; // Buffer for switch expression

unsigned int hash(char* s) {
    unsigned int h = 0;
    while (*s) h = (h << 5) + *s++;
    return h % HASH_SIZE;
}

void add_to_symbol_table(char* name, int type) {
    unsigned int h = hash(name);
    Symbol* new_sym = malloc(sizeof(Symbol));
    new_sym->name = strdup(name);
    new_sym->type = type;
    new_sym->next = hash_table[h];
    hash_table[h] = new_sym;
}

int get_type(char* name) {
    unsigned int h = hash(name);
    Symbol* sym = hash_table[h];
    while (sym) {
        if (strcmp(sym->name, name) == 0) return sym->type;
        sym = sym->next;
    }
    return -1; // Not found
}

/* Wrapper for parser consistency */
int lookup_symbol(char* name) {
    return get_type(name);
}

// --- Quad Instruction Buffer ---
typedef struct {
    char op[10];
    char arg1[20], arg2[20], arg3[20];
    int target; // For JUMP/JMPZ
} Quad;

Quad program[MAX_INSTR];
int next_instr = 1; // Quad is 1-indexed

void emit(char* op, char* a1, char* a2, char* a3) {
    if (next_instr >= MAX_INSTR) return;
    strcpy(program[next_instr].op, op);
    /* Safely initialize operands to avoid garbage characters */
    strcpy(program[next_instr].arg1, a1 ? a1 : "");
    strcpy(program[next_instr].arg2, a2 ? a2 : "");
    strcpy(program[next_instr].arg3, a3 ? a3 : "");
    program[next_instr].target = -1;
    next_instr++;
}

// --- Backpatching Logic ---
// We use the 'target' field of the Quad struct to link instructions in a list
int makelist(int index) {
    return index;
}

int merge(int l1, int l2) {
    if (l1 == 0 || l1 == -1) return l2;
    int temp = l1;
    while (program[temp].target != -1 && program[temp].target != 0) {
        temp = program[temp].target;
    }
    program[temp].target = l2;
    return l1;
}

void backpatch(int list, int target) {
    int next;
    while (list != -1 && list != 0) {
        next = program[list].target;
        program[list].target = target;
        list = next;
    }
}

// --- Temporary Variable Generator ---
int temp_count = 0;
char* new_temp(int type) {
    char* t = malloc(10);
    sprintf(t, "_t%d", temp_count++);
    add_to_symbol_table(t, type);
    return t;
}

extern FILE* yyin;
extern int yyparse();
int error_count = 0;

int main(int argc, char** argv) {
    if (argc != 2) {
        fprintf(stderr, "Usage: cpq <filename>.ou\n");
        return 1;
    }

    char* dot = strrchr(argv[1], '.');
    if (!dot || strcmp(dot, ".ou") != 0) {
        fprintf(stderr, "Error: Extension must be .ou\n");
        return 1;
    }

    yyin = fopen(argv[1], "r");
    if (!yyin) {
        fprintf(stderr, "Error: File %s not found\n", argv[1]);
        return 1;
    }

    if (yyparse() == 0 && !error_count) {
        char out_name[100];
        strcpy(out_name, argv[1]);
        strcpy(strrchr(out_name, '.'), ".qud");
        FILE* out = fopen(out_name, "w");

        for (int i = 1; i < next_instr; i++) {
            if (strcmp(program[i].op, "HALT") == 0) {
                fprintf(out, "HALT\n");
            } else if (strcmp(program[i].op, "JUMP") == 0) {
                fprintf(out, "JUMP %d\n", program[i].target);
            } else if (strcmp(program[i].op, "JMPZ") == 0) {
                fprintf(out, "JMPZ %d %s\n", program[i].target, program[i].arg1);
            } else {
                /* Standard instruction print: OP Arg1 [Arg2] [Arg3]  */
                fprintf(out, "%s %s", program[i].op, program[i].arg1);
                if (strlen(program[i].arg2) > 0) fprintf(out, " %s", program[i].arg2);
                if (strlen(program[i].arg3) > 0) fprintf(out, " %s", program[i].arg3);
                fprintf(out, "\n");
            }
        }
        printf("Compilation successful\n");
        fclose(out);
    } else {
        fprintf(stderr, "Compilation failed: %d errors found.\n", error_count);
    }
    return 0;
}