// The Calculator's bridge to libqalculate (a C++ library, as Caelestia's launcher uses it): one calculator, set up
// once; an expression in, its result (or the error) as text out, in the language's decimal sign.
#include <libqalculate/qalculate.h>
#include <cstdlib>
#include <cstring>

extern "C" {

void agros_qalc_init() {
    if (CALCULATOR) return;
    new Calculator();  // (sets CALCULATOR)
    CALCULATOR->loadExchangeRates();  // (the last downloaded rates, if any: nothing is fetched here)
    CALCULATOR->loadGlobalDefinitions();
    CALCULATOR->loadLocalDefinitions();
}

// 0 and the result in *out, or 1 and the error's text; *out freed with agros_qalc_free. Gives up after msecs. Angles
// in degrees (else radians); numbers read in base inbase and written in outbase (10, or the Programmer mode's 16, 8, 2)
int agros_qalc_eval(const char *expr, int msecs, int degrees, int inbase, int outbase, char **out) {
    EvaluationOptions eo;
    eo.parse_options.angle_unit = degrees ? ANGLE_UNIT_DEGREES : ANGLE_UNIT_RADIANS;
    eo.parse_options.base = inbase;
    PrintOptions po;
    po.base = outbase;
    po.base_display = BASE_DISPLAY_NONE;  // (the base is the row's: "FF", not "0xFF")
    po.use_unicode_signs = true;
    po.number_fraction_format = FRACTION_DECIMAL;
    po.decimalpoint_sign = CALCULATOR->getDecimalPoint();
    po.comma_sign = CALCULATOR->getComma();
    CALCULATOR->clearMessages();
    std::string r = CALCULATOR->calculateAndPrint(CALCULATOR->unlocalizeExpression(expr, eo.parse_options), msecs, eo, po);
    std::string err;
    for (CalculatorMessage *m = CALCULATOR->message(); m; m = CALCULATOR->nextMessage())
        if (m->type() == MESSAGE_ERROR) {
            err = m->message();
            break;
        }
    *out = strdup(err.empty() ? r.c_str() : err.c_str());
    return err.empty() ? 0 : 1;
}

void agros_qalc_free(char *s) { free(s); }

// The language's decimal sign ("," in Portuguese): the keypad's key types it
const char *agros_qalc_decimal_point() { return CALCULATOR->getDecimalPoint().c_str(); }
}
