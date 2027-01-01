#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

#include "../src/banner/banner_core.h"

static bool approx_eq(double a, double b) {
    return fabs(a - b) < 1e-6;
}

static void test_ipad_portrait_and_landscape_layout(void) {
    ab7_banner_config_t cfg;
    ab7_banner_config_init(&cfg);
    assert(approx_eq(cfg.bottom_margin, 24.0));
    assert(approx_eq(cfg.keyboard_height, 0.0));
    assert(approx_eq(cfg.top_offset_ratio, AB7_BANNER_DEFAULT_TOP_OFFSET_RATIO));
    assert(approx_eq(cfg.font_size, AB7_BANNER_DEFAULT_FONT_SIZE));
    assert(approx_eq(cfg.title_font_size, AB7_BANNER_DEFAULT_TITLE_FONT_SIZE));
    assert(strcmp(cfg.font_name, AB7_BANNER_DEFAULT_FONT_NAME) == 0);
    cfg.top_offset_ratio = 1.0;

    /* iPad Air Portrait: container bounds = 768 x 1024, banner = 768 x 66 */
    ab7_size_t portrait = {768.0, 1024.0};
    ab7_size_t banner_p = {768.0, 66.0};
    ab7_rect_t frame_p = ab7_banner_compute_shown_frame(portrait, banner_p, &cfg);
    assert(approx_eq(frame_p.x, 0.0));
    assert(approx_eq(frame_p.width, 768.0));
    assert(approx_eq(frame_p.height, 66.0));
    /* usable_h = 1024 - 66 = 958; 1.0 * 958 = 958 */
    assert(approx_eq(frame_p.y, 958.0));

    /* iPad Air Landscape: container bounds = 1024 x 768, banner = 560 x 66 */
    ab7_size_t landscape = {1024.0, 768.0};
    ab7_size_t banner_l = {560.0, 66.0};
    ab7_rect_t frame_l = ab7_banner_compute_shown_frame(landscape, banner_l, &cfg);
    assert(approx_eq(frame_l.x, (1024.0 - 560.0) * 0.5));
    assert(approx_eq(frame_l.width, 560.0));
    /* usable_h = 768 - 66 = 702; 1.0 * 702 = 702 */
    assert(approx_eq(frame_l.y, 702.0));
}

static void test_entrance_and_dismissal_transitions(void) {
    ab7_banner_config_t cfg;
    ab7_banner_config_init(&cfg);
    cfg.top_offset_ratio = 0.9;

    ab7_size_t portrait = {768.0, 1024.0};
    ab7_size_t banner = {768.0, 66.0};
    double start_y = 0.0, end_y = 0.0;
    /* usable_h = 1024 - 66 = 958; 0.9 * 958 = 862.2 */
    double expected_shown = 0.9 * (1024.0 - 66.0);

    /* Slide in from below bottom edge (1024 -> 862.2) */
    ab7_banner_compute_transition(portrait, banner, &cfg, true, &start_y, &end_y);
    assert(approx_eq(start_y, 1024.0));
    assert(approx_eq(end_y, expected_shown));

    /* Slide out downward off bottom edge (862.2 -> 1024) */
    ab7_banner_compute_transition(portrait, banner, &cfg, false, &start_y, &end_y);
    assert(approx_eq(start_y, expected_shown));
    assert(approx_eq(end_y, 1024.0));

    /* Phase target y prevents layoutSubviews from snapping back during dismiss */
    assert(approx_eq(ab7_banner_target_y_for_phase(AB7_BANNER_PHASE_PRESENTING, portrait, 66.0, &cfg), expected_shown));
    assert(approx_eq(ab7_banner_target_y_for_phase(AB7_BANNER_PHASE_SHOWN, portrait, 66.0, &cfg), expected_shown));
    assert(approx_eq(ab7_banner_target_y_for_phase(AB7_BANNER_PHASE_DISMISSING, portrait, 66.0, &cfg), 1024.0));
    assert(approx_eq(ab7_banner_target_y_for_phase(AB7_BANNER_PHASE_IDLE, portrait, 66.0, &cfg), 1024.0));
}

static void test_keyboard_avoidance(void) {
    ab7_banner_config_t cfg;
    ab7_banner_config_init(&cfg);
    cfg.top_offset_ratio = 0.9;

    ab7_rect_t container = {0.0, 0.0, 768.0, 1024.0};
    ab7_rect_t kb_portrait = {0.0, 760.0, 768.0, 264.0}; /* 264pt keyboard at bottom */

    double overlap = ab7_banner_keyboard_overlap_height(container, kb_portrait, true);
    assert(approx_eq(overlap, 264.0));
    cfg.keyboard_height = overlap;

    ab7_size_t c_size = {768.0, 1024.0};
    double shown_y = ab7_banner_compute_shown_y(c_size, 66.0, &cfg);
    /* usable_h = 1024 - 66 - 264 = 694; 0.9 * 694 = 624.6 */
    assert(approx_eq(shown_y, 0.9 * 694.0));

    /* Keyboard dismissed */
    cfg.keyboard_height = ab7_banner_keyboard_overlap_height(container, kb_portrait, false);
    assert(approx_eq(cfg.keyboard_height, 0.0));
    shown_y = ab7_banner_compute_shown_y(c_size, 66.0, &cfg);
    assert(approx_eq(shown_y, 0.9 * 958.0));
}

static void test_swipe_down_gesture_threshold(void) {
    /* Upward swipe (negative translation.y) must NOT dismiss */
    assert(ab7_banner_should_dismiss_for_pan(-35.0, -500.0, 20.0) == false);
    assert(ab7_banner_should_dismiss_for_pan(0.0, 0.0, 20.0) == false);

    /* Small downward nudge below threshold & low velocity -> snap back */
    assert(ab7_banner_should_dismiss_for_pan(10.0, 50.0, 20.0) == false);

    /* Downward swipe >= threshold -> dismiss */
    assert(ab7_banner_should_dismiss_for_pan(24.0, 100.0, 20.0) == true);

    /* Fast downward flick (> 4pt and velocity >= 300) -> dismiss */
    assert(ab7_banner_should_dismiss_for_pan(8.0, 350.0, 20.0) == true);

    /* Drag clamping */
    assert(approx_eq(ab7_banner_clamp_drag_y(860.4, 20.0), 880.4));
    assert(approx_eq(ab7_banner_clamp_drag_y(860.4, -20.0), 855.4));
}

static void test_remap_top_frame_to_bottom(void) {
    ab7_banner_config_t cfg;
    ab7_banner_config_init(&cfg);
    cfg.top_offset_ratio = 0.9;

    /* 1. iPad Air Portrait: 768 x 1024, banner 768 x 68 -> usable_h = 956, shown = 860.4 */
    ab7_size_t portrait = {768.0, 1024.0};
    double p_shown = 0.9 * (1024.0 - 68.0);
    ab7_rect_t hidden_top_p = {0.0, -68.0, 768.0, 68.0};
    ab7_rect_t remapped_enter_p = ab7_banner_remap_top_frame_to_bottom(hidden_top_p, portrait, &cfg);
    assert(approx_eq(remapped_enter_p.x, 0.0));
    assert(approx_eq(remapped_enter_p.y, 1024.0));
    assert(approx_eq(remapped_enter_p.width, 768.0));
    assert(approx_eq(remapped_enter_p.height, 68.0));

    ab7_rect_t shown_top_p = {0.0, 0.0, 768.0, 68.0};
    ab7_rect_t remapped_shown_p = ab7_banner_remap_top_frame_to_bottom(shown_top_p, portrait, &cfg);
    assert(approx_eq(remapped_shown_p.x, 0.0));
    assert(approx_eq(remapped_shown_p.y, p_shown));
    assert(approx_eq(remapped_shown_p.width, 768.0));
    assert(approx_eq(remapped_shown_p.height, 68.0));

    /* Idempotency when already at bottom (shown and hidden) */
    ab7_rect_t idem_shown_p = ab7_banner_remap_top_frame_to_bottom(remapped_shown_p, portrait, &cfg);
    assert(approx_eq(idem_shown_p.y, p_shown));
    ab7_rect_t idem_hidden_p = ab7_banner_remap_top_frame_to_bottom(remapped_enter_p, portrait, &cfg);
    assert(approx_eq(idem_hidden_p.y, 1024.0));
    /* Relative hidden offset CGRectOffset(shown, 0, -h) -> containerH */
    ab7_rect_t rel_hidden_p = {0.0, p_shown - 68.0, 768.0, 68.0};
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(rel_hidden_p, portrait, &cfg).y, 1024.0));

    /* 2. iPad Air Landscape: 1024 x 768, centered banner 560 x 68 -> usable_h = 700, shown = 630 */
    ab7_size_t landscape = {1024.0, 768.0};
    double l_shown = 0.9 * (768.0 - 68.0);
    ab7_rect_t hidden_top_l = {232.0, -68.0, 560.0, 68.0};
    ab7_rect_t remapped_enter_l = ab7_banner_remap_top_frame_to_bottom(hidden_top_l, landscape, &cfg);
    assert(approx_eq(remapped_enter_l.x, 232.0));
    assert(approx_eq(remapped_enter_l.y, 768.0));

    ab7_rect_t shown_top_l = {232.0, 0.0, 560.0, 68.0};
    ab7_rect_t remapped_shown_l = ab7_banner_remap_top_frame_to_bottom(shown_top_l, landscape, &cfg);
    assert(approx_eq(remapped_shown_l.x, 232.0));
    assert(approx_eq(remapped_shown_l.y, l_shown));
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(remapped_shown_l, landscape, &cfg).y, l_shown));
    ab7_rect_t rel_hidden_l = {232.0, l_shown - 68.0, 560.0, 68.0};
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(rel_hidden_l, landscape, &cfg).y, 768.0));

    /* 3. Keyboard avoidance + idempotency + relative hidden offset */
    cfg.keyboard_height = 264.0;
    double kb_p_shown = 0.9 * (1024.0 - 68.0 - 264.0);
    ab7_rect_t remapped_kb_p = ab7_banner_remap_top_frame_to_bottom(shown_top_p, portrait, &cfg);
    assert(approx_eq(remapped_kb_p.y, kb_p_shown));
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(remapped_kb_p, portrait, &cfg).y, kb_p_shown));
    ab7_rect_t rel_hidden_kb_p = {0.0, kb_p_shown - 68.0, 768.0, 68.0};
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(rel_hidden_kb_p, portrait, &cfg).y, 1024.0));

    cfg.keyboard_height = 352.0;
    double kb_l_shown = 0.9 * (768.0 - 68.0 - 352.0);
    ab7_rect_t remapped_kb_l = ab7_banner_remap_top_frame_to_bottom(shown_top_l, landscape, &cfg);
    assert(approx_eq(remapped_kb_l.y, kb_l_shown));
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(remapped_kb_l, landscape, &cfg).y, kb_l_shown));
}

static void test_top_offset_ratio_and_centered_text_rect(void) {
    ab7_banner_config_t cfg;
    ab7_banner_config_init(&cfg);
    ab7_size_t portrait = {768.0, 1024.0};
    ab7_size_t landscape = {1024.0, 768.0};
    ab7_size_t banner = {768.0, 68.0};

    /* Default top_offset_ratio = 0.9 */
    /* Portrait: 0.9 * (1024 - 68) = 860.4 */
    assert(approx_eq(ab7_banner_compute_shown_y(portrait, 68.0, &cfg), 860.4));
    /* Landscape: 0.9 * (768 - 68) = 630.0 */
    assert(approx_eq(ab7_banner_compute_shown_y(landscape, 68.0, &cfg), 630.0));
    /* Keyboard 264 in portrait: 0.9 * (1024 - 68 - 264) = 622.8 */
    cfg.keyboard_height = 264.0;
    assert(approx_eq(ab7_banner_compute_shown_y(portrait, 68.0, &cfg), 622.8));
    cfg.keyboard_height = 0.0;

    /* top_offset_ratio = 0.0 preserves top edge (y=0) and top hidden state (-h) */
    cfg.top_offset_ratio = 0.0;
    assert(approx_eq(ab7_banner_compute_shown_y(portrait, 68.0, &cfg), 0.0));
    assert(approx_eq(ab7_banner_compute_shown_y(landscape, 68.0, &cfg), 0.0));
    double s_y = 0.0, e_y = 0.0;
    ab7_banner_compute_transition(portrait, banner, &cfg, true, &s_y, &e_y);
    assert(approx_eq(s_y, -68.0) && approx_eq(e_y, 0.0));
    ab7_rect_t top_hidden = {0.0, -68.0, 768.0, 68.0};
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(top_hidden, portrait, &cfg).y, -68.0));

    /* Mid-screen top_offset_ratio = 0.5 slides from bottom (1024) */
    cfg.top_offset_ratio = 0.5;
    assert(approx_eq(ab7_banner_compute_shown_y(portrait, 68.0, &cfg), 0.5 * 956.0));
    assert(approx_eq(ab7_banner_compute_shown_y(landscape, 68.0, &cfg), 0.5 * 700.0));
    ab7_rect_t top_shown = {0.0, 0.0, 768.0, 68.0};
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(top_shown, portrait, &cfg).y, 478.0));
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(top_hidden, portrait, &cfg).y, 1024.0));
    ab7_rect_t mid_rel_hidden = {0.0, 478.0 - 68.0, 768.0, 68.0};
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(mid_rel_hidden, portrait, &cfg).y, 1024.0));
    ab7_rect_t mid_shown = {0.0, 478.0, 768.0, 68.0};
    assert(approx_eq(ab7_banner_remap_top_frame_to_bottom(mid_shown, portrait, &cfg).y, 478.0));

    /* top_offset_ratio = 1.0 places banner flush at bottom usable_h */
    cfg.top_offset_ratio = 1.0;
    assert(approx_eq(ab7_banner_compute_shown_y(portrait, 68.0, &cfg), 956.0));
    assert(approx_eq(ab7_banner_compute_shown_y(landscape, 68.0, &cfg), 700.0));

    /* Out-of-range ratios clamp cleanly to [0.0, 1.0] */
    cfg.top_offset_ratio = 1.8;
    assert(approx_eq(ab7_banner_compute_shown_y(portrait, 68.0, &cfg), 956.0));
    cfg.top_offset_ratio = -0.3;
    assert(approx_eq(ab7_banner_compute_shown_y(portrait, 68.0, &cfg), 0.0));
    ab7_banner_compute_transition(portrait, banner, &cfg, true, &s_y, &e_y);
    assert(approx_eq(s_y, -68.0) && approx_eq(e_y, 0.0));

    /* Centered text rect when show_title == false vs show_title == true */
    ab7_size_t b_size = {560.0, 68.0};
    ab7_rect_t no_title_rect = ab7_banner_compute_centered_text_rect(b_size, 24.0, 16.0, false);
    assert(approx_eq(no_title_rect.x, 16.0));
    assert(approx_eq(no_title_rect.width, 528.0));
    assert(approx_eq(no_title_rect.height, 24.0));
    assert(approx_eq(no_title_rect.y, 22.0)); /* (68 - 24) / 2 */

    ab7_rect_t with_title_rect = ab7_banner_compute_centered_text_rect(b_size, 24.0, 16.0, true);
    assert(approx_eq(with_title_rect.x, 16.0));
    assert(approx_eq(with_title_rect.y, 0.0));
    assert(approx_eq(with_title_rect.width, 528.0));
    assert(approx_eq(with_title_rect.height, 68.0));
}

static void test_two_layer_banner_defaults_and_apps_inheritance(void) {
    ab7_banner_config_t cfg;
    ab7_banner_config_init(&cfg);
    assert(strcmp(cfg.app_name, "com.apple.mobilecal") == 0);
    assert(cfg.show_title == false);
    assert(approx_eq(cfg.top_offset_ratio, 0.9));

    assert(ab7_banner_matches_app(&cfg, "com.apple.mobilecal") == true);
    assert(ab7_banner_matches_app(&cfg, "com.apple.MOBILECAL") == true);
    assert(ab7_banner_matches_app(&cfg, "com.apple.mobilemail") == false);
    assert(ab7_banner_matches_app(&cfg, NULL) == false);
    assert(ab7_banner_matches_app(&cfg, "") == false);

    /* Wildcards "" and "*" match every app */
    cfg.app_name[0] = '\0';
    assert(ab7_banner_matches_app(&cfg, "com.apple.mobilemail") == true);
    snprintf(cfg.app_name, sizeof(cfg.app_name), "*");
    assert(ab7_banner_matches_app(&cfg, "com.apple.mobilemail") == true);

    /* Default two-layer store: banner defaults + mobilecal (show_title=true) + mobileslideshow (font_size=5.0) */
    ab7_banner_store_t store;
    ab7_banner_store_init_defaults(&store);
    assert(approx_eq(store.banner.top_offset_ratio, 0.9));
    assert(store.banner.show_title == false);
    assert(approx_eq(store.banner.font_size, 15.0));
    assert(store.count == 2);

    /* com.apple.mobilecal: only overrides show_title=true; inherits top_offset_ratio=0.9 & font_size=15.0 */
    ab7_banner_config_t resolved_calendar;
    assert(ab7_banner_store_resolve(&store, "com.apple.MOBILECAL", &resolved_calendar) == true);
    assert(strcmp(resolved_calendar.app_name, "com.apple.mobilecal") == 0);
    assert(approx_eq(resolved_calendar.top_offset_ratio, 0.9));
    assert(resolved_calendar.show_title == true);
    assert(approx_eq(resolved_calendar.font_size, 15.0));

    /* com.apple.mobileslideshow: only overrides font_size=5.0; inherits top_offset_ratio=0.9 & show_title=false */
    ab7_banner_config_t resolved_photos;
    assert(ab7_banner_store_resolve(&store, "com.apple.mobileslideshow", &resolved_photos) == true);
    assert(strcmp(resolved_photos.app_name, "com.apple.mobileslideshow") == 0);
    assert(approx_eq(resolved_photos.top_offset_ratio, 0.9));
    assert(resolved_photos.show_title == false);
    assert(approx_eq(resolved_photos.font_size, 5.0));

    /* Unconfigured app returns false -> keeps native system banner */
    ab7_banner_config_t resolved_mail;
    assert(ab7_banner_store_resolve(&store, "com.apple.mobilemail", &resolved_mail) == false);

    /* Updating global banner defaults automatically propagates to non-overridden fields */
    store.banner.top_offset_ratio = 0.75;
    store.banner.font_size = 18.0;
    snprintf(store.banner.font_name, sizeof(store.banner.font_name), "HelveticaNeue");
    assert(ab7_banner_store_resolve(&store, "com.apple.mobilecal", &resolved_calendar) == true);
    assert(approx_eq(resolved_calendar.top_offset_ratio, 0.75));
    assert(resolved_calendar.show_title == true); /* still overridden */
    assert(approx_eq(resolved_calendar.font_size, 18.0)); /* inherited */
    assert(strcmp(resolved_calendar.font_name, "HelveticaNeue") == 0);

    assert(ab7_banner_store_resolve(&store, "com.apple.mobileslideshow", &resolved_photos) == true);
    assert(approx_eq(resolved_photos.top_offset_ratio, 0.75)); /* inherited */
    assert(resolved_photos.show_title == false); /* inherited */
    assert(approx_eq(resolved_photos.font_size, 5.0)); /* still overridden */
    assert(strcmp(resolved_photos.font_name, "HelveticaNeue") == 0);

    /* Wildcard "*" override merges with banner defaults for otherwise unconfigured apps */
    snprintf(store.apps[2].app_name, sizeof(store.apps[2].app_name), "*");
    store.apps[2].field_mask = AB7_BANNER_FIELD_TOP_OFFSET_RATIO;
    store.apps[2].top_offset_ratio = 0.85;
    store.count = 3;
    assert(ab7_banner_store_resolve(&store, "com.apple.mobilemail", &resolved_mail) == true);
    assert(approx_eq(resolved_mail.top_offset_ratio, 0.85));
    assert(resolved_mail.show_title == false);
    assert(approx_eq(resolved_mail.font_size, 18.0));
}

int main(void) {
    test_ipad_portrait_and_landscape_layout();
    test_entrance_and_dismissal_transitions();
    test_keyboard_avoidance();
    test_swipe_down_gesture_threshold();
    test_remap_top_frame_to_bottom();
    test_top_offset_ratio_and_centered_text_rect();
    test_two_layer_banner_defaults_and_apps_inheritance();
    printf("[PASS] test_banner_core: all assertions passed.\n");
    return 0;
}
