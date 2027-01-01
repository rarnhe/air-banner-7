#ifndef AIRBANNER7_BANNER_CORE_H
#define AIRBANNER7_BANNER_CORE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define AB7_BANNER_DEFAULT_BOTTOM_MARGIN 24.0
#define AB7_BANNER_DEFAULT_APP_NAME "com.apple.mobilecal"
#define AB7_BANNER_DEFAULT_TOP_OFFSET_RATIO 0.9
#define AB7_BANNER_DEFAULT_SHOW_TITLE false
#define AB7_BANNER_DEFAULT_FONT_NAME ""
#define AB7_BANNER_DEFAULT_FONT_SIZE 15.0
#define AB7_BANNER_DEFAULT_TITLE_FONT_SIZE 16.0
#define AB7_BANNER_DEFAULT_SWIPE_THRESHOLD 20.0
#define AB7_BANNER_DEFAULT_FLICK_VELOCITY 300.0
#define AB7_BANNER_MAX_APPS 32

#define AB7_BANNER_FIELD_TOP_OFFSET_RATIO (1U << 0)
#define AB7_BANNER_FIELD_SHOW_TITLE       (1U << 1)
#define AB7_BANNER_FIELD_FONT_SIZE        (1U << 2)
#define AB7_BANNER_FIELD_FONT_NAME        (1U << 3)

typedef struct {
    double width;
    double height;
} ab7_size_t;

typedef struct {
    double x;
    double y;
    double width;
    double height;
} ab7_rect_t;

typedef struct {
    double bottom_margin;
    double keyboard_height;
    double dismiss_swipe_threshold;
    char app_name[128];
    double top_offset_ratio;
    bool show_title;
    char font_name[64];
    double font_size;
    double title_font_size;
} ab7_banner_config_t;

typedef struct {
    double top_offset_ratio;
    bool show_title;
    double font_size;
    char font_name[64];
} ab7_banner_defaults_t;

typedef struct {
    char app_name[128];
    unsigned int field_mask;
    double top_offset_ratio;
    bool show_title;
    double font_size;
    char font_name[64];
} ab7_banner_app_override_t;

typedef struct {
    ab7_banner_defaults_t banner;
    ab7_banner_app_override_t apps[AB7_BANNER_MAX_APPS];
    size_t count;
} ab7_banner_store_t;

typedef enum {
    AB7_BANNER_PHASE_IDLE = 0,
    AB7_BANNER_PHASE_PRESENTING = 1,
    AB7_BANNER_PHASE_SHOWN = 2,
    AB7_BANNER_PHASE_DISMISSING = 3
} ab7_banner_phase_t;

/* Default config & two-layer multi-app store */
void ab7_banner_defaults_init(ab7_banner_defaults_t *defaults);
void ab7_banner_config_init(ab7_banner_config_t *cfg);
double ab7_banner_effective_margin(const ab7_banner_config_t *cfg);
bool ab7_banner_matches_app(const ab7_banner_config_t *cfg, const char *section_id);
void ab7_banner_store_init_defaults(ab7_banner_store_t *store);
const ab7_banner_app_override_t *ab7_banner_store_find(const ab7_banner_store_t *store, const char *section_id);
bool ab7_banner_store_resolve(const ab7_banner_store_t *store,
                              const char *section_id,
                              ab7_banner_config_t *out_cfg);

/* Layout & animation coordinate calculations (uses container bounds, not UIScreen) */
double ab7_banner_compute_shown_y(ab7_size_t container_bounds_size,
                                    double banner_height,
                                    const ab7_banner_config_t *cfg);
double ab7_banner_target_y_for_phase(ab7_banner_phase_t phase,
                                     ab7_size_t container_bounds_size,
                                     double banner_height,
                                     const ab7_banner_config_t *cfg);
ab7_rect_t ab7_banner_compute_shown_frame(ab7_size_t container_bounds_size,
                                          ab7_size_t banner_size,
                                          const ab7_banner_config_t *cfg);
double ab7_banner_compute_hidden_y(ab7_size_t container_bounds_size);
double ab7_banner_compute_hidden_y_for_config(ab7_size_t container_bounds_size,
                                              double banner_height,
                                              const ab7_banner_config_t *cfg);
void ab7_banner_compute_transition(ab7_size_t container_bounds_size,
                                   ab7_size_t banner_size,
                                   const ab7_banner_config_t *cfg,
                                   bool presenting,
                                   double *out_start_y,
                                   double *out_end_y);
ab7_rect_t ab7_banner_remap_top_frame_to_bottom(ab7_rect_t proposed,
                                                ab7_size_t container_size,
                                                const ab7_banner_config_t *cfg);
ab7_rect_t ab7_banner_compute_centered_text_rect(ab7_size_t banner_size,
                                                 double content_height,
                                                 double horizontal_padding,
                                                 bool show_title);

/* Keyboard overlap calculation */
double ab7_banner_keyboard_overlap_height(ab7_rect_t container_bounds,
                                          ab7_rect_t keyboard_frame_in_container,
                                          bool is_showing);

/* Swipe-down-to-dismiss gesture logic (translation.y > 0) */
bool ab7_banner_should_dismiss_for_pan(double translation_y,
                                       double velocity_y,
                                       double threshold);
double ab7_banner_clamp_drag_y(double shown_y, double translation_y);


#ifdef __cplusplus
}
#endif

#endif /* AIRBANNER7_BANNER_CORE_H */
