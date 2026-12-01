/* Thunar: a bar along each window's status bar, after Thunar's own text, showing how full the folder's drive is, drawn
 * as a measured drawing: the drive's whole size above the bar, the space used under its filled part and the space free
 * under the rest, each with a line spanning the length it measures (ticks at its ends). Each window follows its own
 * folder (its tabs too), so each shows the drive it's on; the trash, the home drive's (where it is). In the theme's
 * colours (its accent, the warning colour past 90%). Thunar's own text kept to one width (the bar's always the same) and
 * without the free space it ends with (the bar shows it); its space kept where no drive (recent files, network places),
 * the status bar one height everywhere. Thunar's internals it relies on (a ThunarStatusbar in the window,
 * the window's "current-directory"): when one isn't there, no bar, nothing else changes */
#include <gtk/gtk.h>
#include <string.h>
#include <thunarx/thunarx.h>

typedef struct {
    GtkWidget *window;
    guint timer, gen;
    gboolean gone;
    guint64 used, size;
    GCancellable *pending;  // (the query not finished yet, its Query's: a tick waits for it)
} Usage;

typedef struct {
    GtkWidget *area;
    guint gen;
    GCancellable *cancel;
} Query;

// One measure's words, a size and what it is: "120.9 GB used" (exported: tests/thunar-usage.sh)
G_MODULE_EXPORT char *agros_usage_label(guint64 bytes, const char *what) {
    char *s = g_format_size(bytes), *text = g_strdup_printf("%s %s", s, what);
    g_free(s);
    return text;
}

// Where the used and free words go under the bar: each centred under its part, kept inside the bar's ends and apart
// from each other (a nearly full or nearly empty drive: one part too short for its words), the used ones on the left
// (exported: tests/thunar-usage.sh)
G_MODULE_EXPORT void agros_usage_place(double x0, double split, double x1, double used_w, double free_w, double gap,
                                       double *used_x, double *free_x) {
    double ux = (x0 + split) / 2 - used_w / 2, fx = (split + x1) / 2 - free_w / 2;
    if (ux < x0) ux = x0;
    if (fx + free_w > x1) fx = x1 - free_w;
    if (ux + used_w + gap > fx) {
        // (overlapping: pushed apart around the point between them, then kept inside the ends)
        double mid = (ux + used_w + fx) / 2;
        ux = mid - gap / 2 - used_w, fx = mid + gap / 2;
        if (ux < x0) fx += x0 - ux, ux = x0;
        if (fx + free_w > x1) ux -= fx + free_w - x1, fx = x1 - free_w;
    }
    *used_x = ux, *free_x = fx;
}

// Thunar's text without the free space it ends with when nothing's selected ("  |  Free space: 374.9 GB"; its words,
// free_words, in the language Thunar's in, up to the size; none: the text as it is) (exported: tests/thunar-usage.sh)
G_MODULE_EXPORT char *agros_usage_trim(const char *text, const char *free_words) {
    char *mark = g_strconcat("  |  ", free_words, NULL);
    const char *at = *free_words ? g_strrstr(text, mark) : NULL;
    g_free(mark);
    return at ? g_strndup(text, at - text) : g_strdup(text);
}

static const char *free_words(void) {
    static char *w;
    if (!w) {
        const char *f = g_dgettext("thunar", "Free space: %s"), *s = strstr(f, "%s");
        w = s ? g_strndup(f, s - f) : g_strdup("");
    }
    return w;
}

// Each text Thunar puts on its status bar, after GTK's shown it: shown again without the free space
static void trim_text(G_GNUC_UNUSED GtkStatusbar *bar, G_GNUC_UNUSED guint id, const char *text, gpointer label) {
    if (!text) return;
    char *t = agros_usage_trim(text, free_words());
    if (strcmp(t, text)) gtk_label_set_text(label, t);
    g_free(t);
}

#define BAR_H 8.0     // the bar's thickness
#define TICK 4.0      // a measuring line's end ticks
#define GAP 3.0       // between a line and the bar, and a line and its words
#define SIDE 2.0      // the drawing's own margin, so the ends' ticks and round caps aren't cut

static PangoLayout *words(GtkWidget *w, const char *text) {
    PangoLayout *l = gtk_widget_create_pango_layout(w, text);
    PangoAttrList *attrs = pango_attr_list_new();
    pango_attr_list_insert(attrs, pango_attr_scale_new(0.85));
    pango_layout_set_attributes(l, attrs);
    pango_attr_list_unref(attrs);
    return l;
}

// A measuring line from x0 to x1 at y, its end ticks pointing at the bar (dir: +1 down, -1 up)
static void measure(cairo_t *cr, double x0, double x1, double y, double dir) {
    cairo_move_to(cr, x0 + 0.5, y + dir * TICK), cairo_line_to(cr, x0 + 0.5, y + 0.5);
    cairo_line_to(cr, x1 - 0.5, y + 0.5), cairo_line_to(cr, x1 - 0.5, y + dir * TICK);
    cairo_stroke(cr);
}

static void put(cairo_t *cr, PangoLayout *l, double x, double y) {
    cairo_move_to(cr, x, y);
    pango_cairo_show_layout(cr, l);
}

static gboolean draw(GtkWidget *w, cairo_t *cr, gpointer data) {
    Usage *u = data;
    if (!u->size) return FALSE;
    GtkStyleContext *ctx = gtk_widget_get_style_context(w);
    GdkRGBA fg, fill;
    gtk_style_context_get_color(ctx, gtk_style_context_get_state(ctx), &fg);
    double frac = (double)u->used / u->size;
    // (the theme's names for them: adw-gtk3's accent_bg_color and warning_bg_color, Adwaita's accent_color and
    // warning_color; none: the text's colour)
    const char *names[] = {frac > 0.9 ? "warning_bg_color" : "accent_bg_color", frac > 0.9 ? "warning_color" : "accent_color"};
    if (!gtk_style_context_lookup_color(ctx, names[0], &fill) && !gtk_style_context_lookup_color(ctx, names[1], &fill))
        fill = fg;

    char *t_s = agros_usage_label(u->size, "total"), *u_s = agros_usage_label(u->used, "used"),
         *f_s = agros_usage_label(u->size - u->used, "free");
    PangoLayout *total = words(w, t_s), *used = words(w, u_s), *avail = words(w, f_s);
    g_free(t_s), g_free(u_s), g_free(f_s);
    int tw, th, uw, uh, fw, fh;
    pango_layout_get_pixel_size(total, &tw, &th);
    pango_layout_get_pixel_size(used, &uw, &uh);
    pango_layout_get_pixel_size(avail, &fw, &fh);

    double x0 = SIDE, x1 = gtk_widget_get_allocated_width(w) - SIDE, split = x0 + (x1 - x0) * frac;
    // Top to bottom: the total's words, its line, the bar, the used and free lines, their words
    double top_line = th + GAP, bar_y = top_line + TICK + GAP, low_line = bar_y + BAR_H + GAP + TICK, low_words = low_line + GAP;

    // The bar: its empty part faint, its filled part in the accent (round ends, the fill cut to them)
    double r = BAR_H / 2;
    cairo_new_sub_path(cr);
    cairo_arc(cr, x0 + r, bar_y + r, r, G_PI / 2, 3 * G_PI / 2);
    cairo_arc(cr, x1 - r, bar_y + r, r, 3 * G_PI / 2, G_PI / 2);
    cairo_close_path(cr);
    cairo_save(cr);
    cairo_clip_preserve(cr);
    cairo_set_source_rgba(cr, fg.red, fg.green, fg.blue, 0.15);
    cairo_fill(cr);
    gdk_cairo_set_source_rgba(cr, &fill);
    cairo_rectangle(cr, x0, bar_y, split - x0, BAR_H);
    cairo_fill(cr);
    cairo_restore(cr);

    // The lines, fainter than the words; the used and free ones meeting at the fill's end (one tick each side of it)
    cairo_set_line_width(cr, 1);
    cairo_set_source_rgba(cr, fg.red, fg.green, fg.blue, 0.6);
    measure(cr, x0, x1, top_line, 1);
    if (split - x0 >= 2) measure(cr, x0, split, low_line, -1);
    if (x1 - split >= 2) measure(cr, split, x1, low_line, -1);

    double ux, fx;
    agros_usage_place(x0, split, x1, uw, fw, 12, &ux, &fx);
    cairo_set_source_rgba(cr, fg.red, fg.green, fg.blue, 0.85);
    put(cr, total, (x0 + x1) / 2 - tw / 2.0, 0);
    put(cr, used, ux, low_words);
    put(cr, avail, fx, low_words);
    g_object_unref(total), g_object_unref(used), g_object_unref(avail);
    return FALSE;
}

static void got_info(GObject *src, GAsyncResult *res, gpointer data) {
    Query *q = data;
    Usage *u = g_object_get_data(G_OBJECT(q->area), "agros-usage");
    GFileInfo *info = g_file_query_filesystem_info_finish(G_FILE(src), res, NULL);
    if (u && !u->gone && q->gen == u->gen) {  // (an older query, finished after a newer one, dropped)
        guint64 size = info ? g_file_info_get_attribute_uint64(info, G_FILE_ATTRIBUTE_FILESYSTEM_SIZE) : 0;
        guint64 avail = info ? g_file_info_get_attribute_uint64(info, G_FILE_ATTRIBUTE_FILESYSTEM_FREE) : 0;
        if (size && avail <= size) {
            // (used as size - free: the same free space Thunar's text shows beside it)
            u->used = size - avail, u->size = size;
            char *tip = g_strdup_printf("%.0f%% used", 100.0 * u->used / size);
            gtk_widget_set_tooltip_text(q->area, tip);
            g_free(tip);
            gtk_widget_queue_draw(q->area);
        }
        else u->size = 0, gtk_widget_set_tooltip_text(q->area, NULL), gtk_widget_queue_draw(q->area);
    }
    if (u && u->pending == q->cancel) u->pending = NULL;
    if (info) g_object_unref(info);
    g_object_unref(q->cancel);
    g_object_unref(q->area);
    g_free(q);
}

static void update(GtkWidget *area) {
    Usage *u = g_object_get_data(G_OBJECT(area), "agros-usage");
    GObject *dir = NULL;
    u->gen++;
    // (a change of folder: the one still asked about, on a drive that may hang, dropped for the new one)
    if (u->pending) g_cancellable_cancel(u->pending), u->pending = NULL;
    g_object_get(u->window, "current-directory", &dir, NULL);
    GFile *loc = dir && THUNARX_IS_FILE_INFO(dir) ? thunarx_file_info_get_location(THUNARX_FILE_INFO(dir)) : NULL;
    // The trash: the home drive's, where it is (one on another drive's own trash folder aside)
    if (loc && g_file_has_uri_scheme(loc, "trash")) g_object_unref(loc), loc = g_file_new_for_path(g_get_home_dir());
    // Only folders on a drive: no size for recent files, network places
    if (loc && g_file_is_native(loc)) {
        Query *q = g_new(Query, 1);
        q->area = g_object_ref(area), q->gen = u->gen, q->cancel = u->pending = g_cancellable_new();
        g_file_query_filesystem_info_async(loc, G_FILE_ATTRIBUTE_FILESYSTEM_SIZE "," G_FILE_ATTRIBUTE_FILESYSTEM_FREE,
                                           G_PRIORITY_LOW, q->cancel, got_info, q);
    } else {
        u->size = 0;  // (no bar, its space kept)
        gtk_widget_set_tooltip_text(area, NULL);
        gtk_widget_queue_draw(area);
    }
    if (loc) g_object_unref(loc);
    if (dir) g_object_unref(dir);
}

// Every 5 seconds while the window is on screen (files copied in or deleted), besides each change of folder; not while
// the last one hasn't answered (a hung network mount: they'd pile up in GIO's threads)
static gboolean tick(gpointer area) {
    Usage *u = g_object_get_data(G_OBJECT(area), "agros-usage");
    if (gtk_widget_get_mapped(u->window) && !u->pending) update(area);
    return G_SOURCE_CONTINUE;
}

static void area_destroyed(GtkWidget *area, G_GNUC_UNUSED gpointer data) {
    Usage *u = g_object_get_data(G_OBJECT(area), "agros-usage");
    if (u->timer) g_source_remove(u->timer), u->timer = 0;
    if (u->pending) g_cancellable_cancel(u->pending), u->pending = NULL;
    u->gone = TRUE;
}

static void find_statusbar(GtkWidget *w, gpointer found) {
    GType type = g_type_from_name("ThunarStatusbar");
    if (*(GtkWidget **)found) return;
    if (type && G_TYPE_CHECK_INSTANCE_TYPE(w, type)) *(GtkWidget **)found = w;
    else if (GTK_IS_CONTAINER(w)) gtk_container_foreach(GTK_CONTAINER(w), find_statusbar, found);
}

static void attach(GtkWidget *window) {
    GtkWidget *statusbar = NULL;
    if (g_object_get_data(G_OBJECT(window), "agros-usage-done")) return;
    g_object_set_data(G_OBJECT(window), "agros-usage-done", GINT_TO_POINTER(1));
    GParamSpec *p = g_object_class_find_property(G_OBJECT_GET_CLASS(window), "current-directory");
    if (!p || !g_type_is_a(p->value_type, G_TYPE_OBJECT) || !(p->flags & G_PARAM_READABLE)) return;
    gtk_container_foreach(GTK_CONTAINER(window), find_statusbar, &statusbar);
    if (!statusbar || !GTK_IS_STATUSBAR(statusbar)) return;

    // Thunar's text: one width, whatever it says (a long one cut short), so the bar's the same width in every folder;
    // without the free space
    GList *kids = gtk_container_get_children(GTK_CONTAINER(gtk_statusbar_get_message_area(GTK_STATUSBAR(statusbar))));
    if (kids && GTK_IS_LABEL(kids->data)) {
        gtk_label_set_ellipsize(kids->data, PANGO_ELLIPSIZE_END);
        gtk_label_set_width_chars(kids->data, 44);
        gtk_label_set_max_width_chars(kids->data, 44);
        gtk_label_set_xalign(kids->data, 0);
        g_signal_connect_after(statusbar, "text-pushed", G_CALLBACK(trim_text), kids->data);
    }
    g_list_free(kids);

    // Along the status bar: Thunar's text then the drawing over the rest, as tall as its two rows of words, two lines
    // and the bar (with or without a bar to draw)
    GtkWidget *area = gtk_drawing_area_new();
    PangoLayout *probe = words(area, "0");
    int h;
    pango_layout_get_pixel_size(probe, NULL, &h);
    g_object_unref(probe);
    gtk_widget_set_size_request(area, 200, (int)(2 * h + 4 * GAP + 2 * TICK + BAR_H + 1));
    gtk_widget_set_valign(area, GTK_ALIGN_CENTER);
    gtk_widget_set_margin_start(area, 12);
    gtk_widget_set_margin_end(area, 12);
    GList *own = gtk_container_get_children(GTK_CONTAINER(statusbar));
    for (GList *l = own; l; l = l->next) {
        gboolean expand, fill;
        guint padding;
        GtkPackType type;
        gtk_box_query_child_packing(GTK_BOX(statusbar), l->data, &expand, &fill, &padding, &type);
        gtk_box_set_child_packing(GTK_BOX(statusbar), l->data, FALSE, fill, padding, type);
    }
    g_list_free(own);
    gtk_box_pack_end(GTK_BOX(statusbar), area, TRUE, TRUE, 0);
    gtk_widget_show(area);

    Usage *u = g_new0(Usage, 1);
    u->window = window;
    g_object_set_data_full(G_OBJECT(area), "agros-usage", u, g_free);
    g_signal_connect(area, "draw", G_CALLBACK(draw), u);
    g_signal_connect(area, "destroy", G_CALLBACK(area_destroyed), NULL);
    g_signal_connect_object(window, "notify::current-directory", G_CALLBACK(update), area, G_CONNECT_SWAPPED);
    u->timer = g_timeout_add_seconds(5, tick, area);
    update(area);
}

static gboolean on_map(G_GNUC_UNUSED GSignalInvocationHint *hint, G_GNUC_UNUSED guint n, const GValue *params,
                       G_GNUC_UNUSED gpointer data) {
    GType type = g_type_from_name("ThunarWindow");
    GObject *w = g_value_get_object(&params[0]);
    if (type && G_TYPE_CHECK_INSTANCE_TYPE(w, type)) attach(GTK_WIDGET(w));
    return TRUE;
}

G_MODULE_EXPORT void thunar_extension_initialize(ThunarxProviderPlugin *plugin) {
    static gboolean done;
    // (resident: its hook and bars outlive the call that loaded it)
    thunarx_provider_plugin_set_resident(plugin, TRUE);
    if (done) return;
    done = TRUE;
    // Each Thunar window as it comes on screen (the first is still being made when this loads)
    g_signal_add_emission_hook(g_signal_lookup("map", GTK_TYPE_WIDGET), 0, on_map, NULL, NULL);
    GList *wins = gtk_window_list_toplevels();
    for (GList *l = wins; l; l = l->next) {
        GType type = g_type_from_name("ThunarWindow");
        if (type && G_TYPE_CHECK_INSTANCE_TYPE(l->data, type) && gtk_widget_get_mapped(l->data)) attach(l->data);
    }
    g_list_free(wins);
}

G_MODULE_EXPORT void thunar_extension_shutdown(void) {}

G_MODULE_EXPORT void thunar_extension_list_types(const GType **types, gint *n_types) {
    *types = NULL;
    *n_types = 0;
}
