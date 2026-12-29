/*
 * Tells which op was running when perl called $SIG{__WARN__}, and what its operands were.
 *
 * No op is changed for this, so a program runs as fast as without it. All is read from what perl has kept to go on
 * after the handler. docs/design.md tells more.
 */
#define PERL_NO_GET_CONTEXT
#include "EXTERN.h"
#include "perl.h"
#include "XSUB.h"

typedef struct {
    SV    **top;
    SSize_t count;
} values_t;

/* To call the handler, perl has saved PL_op. It is the last one saved, as the handler has not called anything through C. */
static const OP *interrupted_op(pTHX) {
    I32 i = PL_savestack_ix;
    while (i > 0) {
        const ANY *entry = &PL_savestack[i - 1];
        const U8 type = entry->any_uv & SAVE_MASK;
        if (type == SAVEt_OP) return (const OP *)entry[-1].any_ptr;
        i -= 1 + leave_scope_arg_counts[type];
        if (type == SAVEt_ALLOC) i -= entry->any_uv >> SAVE_TIGHT_SHIFT;
    }
    return NULL;
}

/* The handler has a stack of its own, so the values are on the one before */
static values_t interrupted_values(pTHX) {
    values_t values = { NULL, 0 };
    const PERL_SI *info = PL_curstackinfo;
    while (info && info->si_type != PERLSI_WARNHOOK) info = info->si_prev;
    if (info && info->si_prev) {
        values.count = AvFILLp(info->si_prev->si_stack);
        values.top = AvARRAY(info->si_prev->si_stack) + values.count;
    }
    return values;
}

/* A copy which leaves the value alone: a tied one is not fetched again, and a temporary one keeps its text.
 * What is a number and a text, as $!, is only the number here. */
static SV *copy_of(pTHX_ SV *value) { return SvNIOK(value) ? newSVnv(SvNV_nomg(value)) : newSVsv_nomg(value); }

/* The left and the right operand, or nothing when these are not two scalars, as for $hash{...} */
static AV *operands_of(pTHX_ const OP *op, values_t values) {
    AV *operands;
    if ((PL_opargs[op->op_type] & OA_CLASS_MASK) != OA_BINOP || values.count < 2) return NULL;
    if (SvTYPE(values.top[-1]) >= SVt_PVAV || SvTYPE(values.top[0]) >= SVt_PVAV) return NULL;
    operands = newAV();
    /* On the left of (...) x 3 is a list, of which this is the last value */
    av_push(operands, op->op_type == OP_REPEAT && op->op_private & OPpREPEAT_DOLIST ? newSViv(0) : copy_of(aTHX_ values.top[-1]));
    av_push(operands, copy_of(aTHX_ values.top[0]));
    return operands;
}

typedef enum { IS_DEFINED, IS_UNDEFINED, IS_UNKNOWN } state_t;

/* What a tied variable returns is not known before its turn, and to ask it would run its code. $1 can be read. */
static state_t state_of(pTHX_ SV *value) {
    const MAGIC *magic;
    SV *copy;
    state_t state;
    if (!SvGMAGICAL(value)) return SvOK(value) ? IS_DEFINED : IS_UNDEFINED;
    for (magic = SvMAGIC(value); magic; magic = magic->mg_moremagic) if (magic->mg_type != PERL_MAGIC_sv) return IS_UNKNOWN;
    copy = newSVsv(value);
    state = SvOK(copy) ? IS_DEFINED : IS_UNDEFINED;
    SvREFCNT_dec_NN(copy);
    return state;
}

/* The indexes of the arguments of a multiconcat that are not defined. They all are still on the stack. */
static AV *undefined_arguments(pTHX_ const OP *op, values_t values) {
    const SSize_t count = cUNOP_AUXx(op)->op_aux[PERL_MULTICONCAT_IX_NARGS].ssize;
    const bool is_assignment = op->op_flags & OPf_STACKED && !(op->op_private & OPpMULTICONCAT_APPEND);
    AV *undefined = newAV();
    SSize_t i, unknown = -1, unknown_count = 0;
    SV **first = values.top - count + 1 - is_assignment;    /* what is assigned to is above them */
    if (values.count < count + is_assignment) return undefined;
    for (i = 0; i < count; i++) {
        const state_t state = state_of(aTHX_ first[i]);
        if (state == IS_UNKNOWN) { unknown = i; unknown_count++; }
        else if (state == IS_UNDEFINED) av_push(undefined, newSViv(i));
    }
    /* The message is about one of them, so it is clear only when there is no other */
    if (unknown_count == 1 && av_count(undefined) == 0) av_push(undefined, newSViv(unknown));
    else if (unknown_count > 0) av_clear(undefined);
    return undefined;
}

/* The text before, between and after the arguments of a multiconcat, undef where there is none */
static AV *constants_of(pTHX_ const OP *op) {
    const UNOP_AUX_item *aux = cUNOP_AUXx(op)->op_aux;
    const bool is_utf8 = !aux[PERL_MULTICONCAT_IX_PLAIN_PV].pv;
    const char *text = is_utf8 ? aux[PERL_MULTICONCAT_IX_UTF8_PV].pv : aux[PERL_MULTICONCAT_IX_PLAIN_PV].pv;
    AV *constants = newAV();
    SSize_t i;
    for (i = 0; i <= aux[PERL_MULTICONCAT_IX_NARGS].ssize; i++) {
        const SSize_t length = aux[PERL_MULTICONCAT_IX_LENGTHS + i].ssize;
        av_push(constants, length < 0 ? newSV(0) : newSVpvn_utf8(text, length, is_utf8));
        if (length > 0) text += length;
    }
    return constants;
}

MODULE = Devel::Pinpoint  PACKAGE = Devel::Pinpoint

PROTOTYPES: DISABLE

# { op, address } of the op that has warned, with { operands } or { undefined, constants }
SV *
_interrupted()
  CODE:
    const OP *op = interrupted_op(aTHX);
    const values_t values = interrupted_values(aTHX);
    HV *found;
    AV *operands;
    if (!op || !values.top) XSRETURN_UNDEF;
    found = newHV();
    RETVAL = newRV_noinc((SV *)found);
    (void)hv_stores(found, "op", newSVpv(PL_op_name[op->op_type], 0));
    (void)hv_stores(found, "address", newSVuv(PTR2UV(op)));
    if (op->op_type == OP_MULTICONCAT) {
        (void)hv_stores(found, "undefined", newRV_noinc((SV *)undefined_arguments(aTHX_ op, values)));
        (void)hv_stores(found, "constants", newRV_noinc((SV *)constants_of(aTHX_ op)));
    }
    else if ((operands = operands_of(aTHX_ op, values))) (void)hv_stores(found, "operands", newRV_noinc((SV *)operands));
  OUTPUT:
    RETVAL
