#include "banner_core.h"

#include <ctype.h>
#include <stdio.h>
#include <string.h>

static bool ab7_banner_iequal_span(const char *a, size_t a_len, const char *b) {
    if (!a || !b) return false;
    size_t b_len = strlen(b);
    if (a_len != b_len) return false;
    for (size_t i = 0; i < a_len; i++) {
        if (tolower((unsigned char)a[i]) != tolower((unsigned char)b[i])) {
            return false;
        }
    }
    return true;
}

static double ab7_banner_clamp_ratio(double ratio) {
    if (!(ratio >= 0.0)) {
        return (ratio < 0.0) ? 0.0 : AB7_BANNER_DEFAULT_TOP_OFFSET_RATIO;
    }
    if (ratio > 1.0) {
        return 1.0;
    }
    return ratio;
}

void ab7_banner_defaults_init(ab7_banner_defaults_t *defaults) {
    if (!defaults) {
        return;
    }
    memset(defaults, 0, sizeof(*defaults));
    defaults->top_offset_ratio = AB7_BANNER_DEFAULT_TOP_OFFSET_RATIO;
    defaults->show_title = AB7_BANNER_DEFAULT_SHOW_TITLE;
    defaults->font_size = AB7_BANNER_DEFAULT_FONT_SIZE;
    defaults->font_name[0] = '\0';
}

void ab7_banner_config_init(ab7_banner_config_t *cfg) {
    if (!cfg) {
        return;
    }
    memset(cfg, 0, sizeof(*cfg));
    cfg->bottom_margin = AB7_BANNER_DEFAULT_BOTTOM_MARGIN;
    cfg->keyboard_height = 0.0;
    cfg->dismiss_swipe_threshold = AB7_BANNER_DEFAULT_SWIPE_THRESHOLD;
    snprintf(cfg->app_name, sizeof(cfg->app_name), "%s", AB7_BANNER_DEFAULT_APP_NAME);
    cfg->top_offset_ratio = AB7_BANNER_DEFAULT_TOP_OFFSET_RATIO;
    cfg->show_title = AB7_BANNER_DEFAULT_SHOW_TITLE;
    snprintf(cfg->font_name, sizeof(cfg->font_name), "%s", AB7_BANNER_DEFAULT_FONT_NAME);
    cfg->font_size = AB7_BANNER_DEFAULT_FONT_SIZE;
    cfg->title_font_size = AB7_BANNER_DEFAULT_TITLE_FONT_SIZE;
}

static bool ab7_banner_rule_matches_pattern(const char *pattern, const char *section_id) {
    if (!pattern) return false;
    const char *p = pattern;
    while (*p && isspace((unsigned char)*p)) p++;
    size_t total_len = strlen(p);
    while (total_len > 0 && isspace((unsigned char)p[total_len - 1])) total_len--;
    if (total_len == 0 || (total_len == 1 && p[0] == '*')) {
        return true;
    }
    if (!section_id || section_id[0] == '\0') {
        return false;
    }
    const char *cur = p;
    const char *end = p + total_len;
    while (cur < end) {
        const char *comma = (const char *)memchr(cur, ',', (size_t)(end - cur));
        const char *tok_end = comma ? comma : end;
        while (cur < tok_end && isspace((unsigned char)*cur)) cur++;
        while (tok_end > cur && isspace((unsigned char)tok_end[-1])) tok_end--;
        size_t tok_len = (size_t)(tok_end - cur);
        if (tok_len > 0) {
            if ((tok_len == 1 && cur[0] == '*') || ab7_banner_iequal_span(cur, tok_len, section_id)) {
                return true;
            }
        }
        if (!comma) break;
        cur = comma + 1;
    }
    return false;
}

bool ab7_banner_matches_app(const ab7_banner_config_t *cfg, const char *section_id) {
    if (!cfg) {
        return true;
    }
    return ab7_banner_rule_matches_pattern(cfg->app_name, section_id);
}

void ab7_banner_store_init_defaults(ab7_banner_store_t *store) {
    if (!store) return;
    memset(store, 0, sizeof(*store));
    ab7_banner_defaults_init(&store->banner);

    ab7_banner_app_override_t *a0 = &store->apps[0];
    snprintf(a0->app_name, sizeof(a0->app_name), "com.apple.mobilecal");
    a0->field_mask = AB7_BANNER_FIELD_SHOW_TITLE;
    a0->show_title = true;

    ab7_banner_app_override_t *a1 = &store->apps[1];
    snprintf(a1->app_name, sizeof(a1->app_name), "com.apple.mobileslideshow");
    a1->field_mask = AB7_BANNER_FIELD_FONT_SIZE;
    a1->font_size = 5.0;

    store->count = 2;
}

const ab7_banner_app_override_t *ab7_banner_store_find(const ab7_banner_store_t *store, const char *section_id) {
    if (!store || store->count == 0 || !section_id || section_id[0] == '\0') {
        return NULL;
    }
    const ab7_banner_app_override_t *wildcard_rule = NULL;
    for (size_t i = 0; i < store->count && i < AB7_BANNER_MAX_APPS; i++) {
        const ab7_banner_app_override_t *r = &store->apps[i];
        if (strcmp(r->app_name, "*") == 0) {
            if (!wildcard_rule) wildcard_rule = r;
            continue;
        }
        if (ab7_banner_rule_matches_pattern(r->app_name, section_id)) {
            return r;
        }
    }
    return wildcard_rule;
}

bool ab7_banner_store_resolve(const ab7_banner_store_t *store,
                              const char *section_id,
                              ab7_banner_config_t *out_cfg) {
    if (!store || !out_cfg) {
        return false;
    }
    const ab7_banner_app_override_t *ov = ab7_banner_store_find(store, section_id);
    if (!ov) {
        return false;
    }

    ab7_banner_config_init(out_cfg);
    out_cfg->top_offset_ratio = ab7_banner_clamp_ratio(store->banner.top_offset_ratio);
    out_cfg->show_title = store->banner.show_title;
    out_cfg->font_size = (store->banner.font_size >= 0.0)
        ? store->banner.font_size
        : AB7_BANNER_DEFAULT_FONT_SIZE;
    snprintf(out_cfg->font_name, sizeof(out_cfg->font_name), "%s", store->banner.font_name);

    snprintf(out_cfg->app_name, sizeof(out_cfg->app_name), "%s", ov->app_name);
    if ((ov->field_mask & AB7_BANNER_FIELD_TOP_OFFSET_RATIO) != 0) {
        out_cfg->top_offset_ratio = ab7_banner_clamp_ratio(ov->top_offset_ratio);
    }
    if ((ov->field_mask & AB7_BANNER_FIELD_SHOW_TITLE) != 0) {
        out_cfg->show_title = ov->show_title;
    }
    if ((ov->field_mask & AB7_BANNER_FIELD_FONT_SIZE) != 0) {
        if (ov->font_size >= 0.0) {
            out_cfg->font_size = ov->font_size;
        }
    }
    if ((ov->field_mask & AB7_BANNER_FIELD_FONT_NAME) != 0) {
        snprintf(out_cfg->font_name, sizeof(out_cfg->font_name), "%s", ov->font_name);
    }
    return true;
}

double ab7_banner_effective_margin(const ab7_banner_config_t *cfg) {
    if (!cfg) {
        return AB7_BANNER_DEFAULT_BOTTOM_MARGIN;
    }
    double margin = (cfg->bottom_margin >= 0.0) ? cfg->bottom_margin : AB7_BANNER_DEFAULT_BOTTOM_MARGIN;
    double kb = (cfg->keyboard_height > 0.0) ? cfg->keyboard_height : 0.0;
    return margin + kb;
}

double ab7_banner_compute_shown_y(ab7_size_t container_bounds_size,
                                    double banner_height,
                                    const ab7_banner_config_t *cfg) {
    double h = (banner_height > 0.0) ? banner_height : 0.0;
    double kb = (cfg && cfg->keyboard_height > 0.0) ? cfg->keyboard_height : 0.0;
    double usable_h = container_bounds_size.height - h - kb;
    if (usable_h < 0.0) {
        usable_h = 0.0;
    }
    double ratio = cfg ? ab7_banner_clamp_ratio(cfg->top_offset_ratio) : AB7_BANNER_DEFAULT_TOP_OFFSET_RATIO;
    return ratio * usable_h;
}

double ab7_banner_compute_hidden_y_for_config(ab7_size_t container_bounds_size,
                                              double banner_height,
                                              const ab7_banner_config_t *cfg) {
    double ratio = cfg ? ab7_banner_clamp_ratio(cfg->top_offset_ratio) : AB7_BANNER_DEFAULT_TOP_OFFSET_RATIO;
    if (ratio == 0.0) {
        double h = (banner_height > 0.0) ? banner_height : 0.0;
        return -h;
    }
    return ab7_banner_compute_hidden_y(container_bounds_size);
}

double ab7_banner_target_y_for_phase(ab7_banner_phase_t phase,
                                     ab7_size_t container_bounds_size,
                                     double banner_height,
                                     const ab7_banner_config_t *cfg) {
    if (phase == AB7_BANNER_PHASE_DISMISSING || phase == AB7_BANNER_PHASE_IDLE) {
        return ab7_banner_compute_hidden_y_for_config(container_bounds_size, banner_height, cfg);
    }
    return ab7_banner_compute_shown_y(container_bounds_size, banner_height, cfg);
}

ab7_rect_t ab7_banner_compute_shown_frame(ab7_size_t container_bounds_size,
                                          ab7_size_t banner_size,
                                          const ab7_banner_config_t *cfg) {
    ab7_rect_t rect;
    rect.width = (banner_size.width > 0.0) ? banner_size.width : container_bounds_size.width;
    if (container_bounds_size.width > 0.0 && rect.width > container_bounds_size.width) {
        rect.width = container_bounds_size.width;
    }
    rect.height = (banner_size.height > 0.0) ? banner_size.height : 0.0;
    rect.x = (container_bounds_size.width > rect.width)
        ? (container_bounds_size.width - rect.width) * 0.5
        : 0.0;
    rect.y = ab7_banner_compute_shown_y(container_bounds_size, rect.height, cfg);
    return rect;
}

double ab7_banner_compute_hidden_y(ab7_size_t container_bounds_size) {
    return (container_bounds_size.height > 0.0) ? container_bounds_size.height : 0.0;
}

void ab7_banner_compute_transition(ab7_size_t container_bounds_size,
                                   ab7_size_t banner_size,
                                   const ab7_banner_config_t *cfg,
                                   bool presenting,
                                   double *out_start_y,
                                   double *out_end_y) {
    double hidden_y = ab7_banner_compute_hidden_y_for_config(container_bounds_size, banner_size.height, cfg);
    double shown_y = ab7_banner_compute_shown_y(container_bounds_size, banner_size.height, cfg);
    if (presenting) {
        if (out_start_y) *out_start_y = hidden_y;
        if (out_end_y) *out_end_y = shown_y;
    } else {
        if (out_start_y) *out_start_y = shown_y;
        if (out_end_y) *out_end_y = hidden_y;
    }
}

ab7_rect_t ab7_banner_remap_top_frame_to_bottom(ab7_rect_t proposed,
                                                ab7_size_t container_size,
                                                const ab7_banner_config_t *cfg) {
    ab7_rect_t out = proposed;
    if (container_size.height <= 0.0 || proposed.height <= 0.0) {
        return out;
    }
    double ratio = cfg ? ab7_banner_clamp_ratio(cfg->top_offset_ratio) : AB7_BANNER_DEFAULT_TOP_OFFSET_RATIO;
    if (ratio == 0.0) {
        return out;
    }
    double shown_y = ab7_banner_compute_shown_y(container_size, proposed.height, cfg);
    double hidden_y = ab7_banner_compute_hidden_y_for_config(container_size, proposed.height, cfg);
    if (proposed.y < 0.0) {
        out.y = hidden_y;
    } else if (proposed.y <= 20.0) {
        out.y = shown_y;
    } else if (proposed.y < shown_y - proposed.height * 0.5) {
        if (proposed.y < container_size.height * 0.5 && shown_y >= container_size.height * 0.5) {
            out.y = shown_y;
        } else {
            out.y = hidden_y;
        }
    }
    return out;
}

ab7_rect_t ab7_banner_compute_centered_text_rect(ab7_size_t banner_size,
                                                 double content_height,
                                                 double horizontal_padding,
                                                 bool show_title) {
    ab7_rect_t r = { 0.0, 0.0, 0.0, 0.0 };
    if (banner_size.width <= 0.0 || banner_size.height <= 0.0) {
        return r;
    }
    double pad = (horizontal_padding >= 0.0) ? horizontal_padding : 16.0;
    double w = banner_size.width - pad * 2.0;
    if (w < 0.0) {
        w = 0.0;
        pad = 0.0;
    }
    r.x = pad;
    r.width = w;
    if (show_title) {
        r.y = 0.0;
        r.height = banner_size.height;
    } else {
        double h = (content_height > 0.0) ? content_height : banner_size.height;
        if (h > banner_size.height) {
            h = banner_size.height;
        }
        double y = (banner_size.height - h) * 0.5;
        if (y < 0.0) y = 0.0;
        r.y = y;
        r.height = h;
    }
    return r;
}

double ab7_banner_keyboard_overlap_height(ab7_rect_t container_bounds,
                                          ab7_rect_t keyboard_frame_in_container,
                                          bool is_showing) {
    if (!is_showing || container_bounds.height <= 0.0 || keyboard_frame_in_container.height <= 0.0) {
        return 0.0;
    }
    double c_top = container_bounds.y;
    double c_bottom = container_bounds.y + container_bounds.height;
    double k_top = keyboard_frame_in_container.y;
    double k_bottom = keyboard_frame_in_container.y + keyboard_frame_in_container.height;

    double overlap_top = (k_top > c_top) ? k_top : c_top;
    double overlap_bottom = (k_bottom < c_bottom) ? k_bottom : c_bottom;
    if (overlap_bottom <= overlap_top) {
        return 0.0;
    }
    return overlap_bottom - overlap_top;
}

bool ab7_banner_should_dismiss_for_pan(double translation_y,
                                       double velocity_y,
                                       double threshold) {
    double safe_threshold = (threshold > 0.0) ? threshold : AB7_BANNER_DEFAULT_SWIPE_THRESHOLD;
    if (translation_y <= 0.0) {
        /* Bottom banner: upward swipe must NEVER dismiss */
        return false;
    }
    if (translation_y >= safe_threshold) {
        return true;
    }
    if (velocity_y >= AB7_BANNER_DEFAULT_FLICK_VELOCITY && translation_y > 4.0) {
        return true;
    }
    return false;
}

double ab7_banner_clamp_drag_y(double shown_y, double translation_y) {
    if (translation_y < 0.0) {
        /* Slight upward rubber-band resistance above resting position */
        return shown_y + translation_y * 0.25;
    }
    return shown_y + translation_y;
}
