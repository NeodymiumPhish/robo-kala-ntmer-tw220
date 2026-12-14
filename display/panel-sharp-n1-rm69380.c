// SPDX-License-Identifier: GPL-2.0-only
/*
 * Based on panel-raydium-rm69380.c
 * Copyright (c) 2024 David Wronek <david@mainlining.org>
 */

#include <linux/backlight.h>
#include <linux/delay.h>
#include <linux/gpio/consumer.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/of_graph.h>
#include <linux/regulator/consumer.h>

#include <video/mipi_display.h>

#include <drm/drm_mipi_dsi.h>
#include <drm/drm_modes.h>
#include <drm/drm_panel.h>
#include <drm/drm_probe_helper.h>

struct tw220_panel {
	struct drm_panel panel;
	struct mipi_dsi_device *dsi[2];
	struct regulator_bulk_data supplies[2];
	struct regulator *elvdd;
	struct gpio_desc *reset_gpio;
	struct gpio_desc *enable_gpio;
	struct gpio_desc *mode_gpio;
	struct mutex dsi_lock;
};

static struct tw220_panel *to_tw220_panel(struct drm_panel *panel)
{
	return container_of(panel, struct tw220_panel, panel);
}

static int tw220_on(struct tw220_panel *ctx)
{
	struct mipi_dsi_device *dsi0 = ctx->dsi[0];
	struct mipi_dsi_device *dsi1 = ctx->dsi[1];
	struct mipi_dsi_multi_context dsi_ctx = { 0 };

	mutex_lock(&ctx->dsi_lock);
	msleep(50);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xfe, 0xd1);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xd3, 0x00);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xd0, 0x00);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xd2, 0x00);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xd4, 0x00);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xb4, 0x01);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xfe, 0xa1);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xb1, 0x04);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xcd, 0x6b);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xce, 0xbb);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xfe, 0x40);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xb3, 0x08);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xfe, 0x26);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0x32, 0x07);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xfe, 0x00);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1,
					  MIPI_DCS_WRITE_CONTROL_DISPLAY, 0x28);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xc2, 0x08);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, MIPI_DCS_SET_TEAR_ON, 0x00);
	mipi_dsi_dual_generic_write_seq_multi(&dsi_ctx, dsi0, dsi1,
					      MIPI_DCS_SET_DISPLAY_BRIGHTNESS, 0x07, 0xff);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, MIPI_DCS_EXIT_SLEEP_MODE);
	mipi_dsi_msleep(&dsi_ctx, 150);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, MIPI_DCS_SET_DISPLAY_ON);
	mipi_dsi_msleep(&dsi_ctx, 32);
	mutex_unlock(&ctx->dsi_lock);

	return dsi_ctx.accum_err;
}

static int tw220_off(struct tw220_panel *ctx)
{
	struct mipi_dsi_device *dsi0 = ctx->dsi[0];
	struct mipi_dsi_device *dsi1 = ctx->dsi[1];
	struct mipi_dsi_multi_context dsi_ctx = { 0 };

	mutex_lock(&ctx->dsi_lock);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, 0xfe, 0x00);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, MIPI_DCS_SET_DISPLAY_OFF);
	mipi_dsi_msleep(&dsi_ctx, 40);
	mipi_dsi_dual_dcs_write_seq_multi(&dsi_ctx, dsi0, dsi1, MIPI_DCS_ENTER_SLEEP_MODE);
	mipi_dsi_msleep(&dsi_ctx, 40);
	mutex_unlock(&ctx->dsi_lock);

	return dsi_ctx.accum_err;
}

static int tw220_prepare(struct drm_panel *panel)
{
	struct tw220_panel *ctx = to_tw220_panel(panel);
	int ret, err;

	ret = regulator_bulk_enable(ARRAY_SIZE(ctx->supplies), ctx->supplies);
	if (ret)
		return ret;

	ret = regulator_enable(ctx->elvdd);
	if (ret) {
		dev_err(panel->dev, "Failed to enable elvdd: %d\n", ret);
		goto disable_supplies;
	}

	gpiod_set_value_cansleep(ctx->enable_gpio, 1);
	usleep_range(15000, 16000);
	gpiod_set_value_cansleep(ctx->mode_gpio, 1);
	usleep_range(8000, 9000);
	gpiod_set_value_cansleep(ctx->reset_gpio, 0);

	ret = tw220_on(ctx);
	if (ret) {
		dev_err(panel->dev, "Failed to initialize panel: %d\n", ret);
		gpiod_set_value_cansleep(ctx->reset_gpio, 1);
		gpiod_set_value_cansleep(ctx->mode_gpio, 0);
		err = regulator_disable(ctx->elvdd);
		if (err)
			dev_err(panel->dev, "Failed to disable elvdd: %d\n", err);
		goto disable_supplies;
	}

	return 0;

disable_supplies:
	regulator_bulk_disable(ARRAY_SIZE(ctx->supplies), ctx->supplies);
	usleep_range(5000, 6000);
	gpiod_set_value_cansleep(ctx->enable_gpio, 0);
	return ret;
}

static int tw220_unprepare(struct drm_panel *panel)
{
	struct tw220_panel *ctx = to_tw220_panel(panel);
	int ret;

	ret = tw220_off(ctx);
	if (ret)
		dev_err(panel->dev, "Failed to turn off panel: %d\n", ret);

	gpiod_set_value_cansleep(ctx->reset_gpio, 1);
	gpiod_set_value_cansleep(ctx->mode_gpio, 0);
	ret = regulator_disable(ctx->elvdd);
	if (ret)
		dev_err(panel->dev, "Failed to disable elvdd: %d\n", ret);
	regulator_bulk_disable(ARRAY_SIZE(ctx->supplies), ctx->supplies);
	usleep_range(5000, 6000);
	gpiod_set_value_cansleep(ctx->enable_gpio, 0);

	return 0;
}

static const struct drm_display_mode tw220_mode = {
	.clock = (2560 + 32 + 12 + 38) * (1600 + 20 + 4 + 8) * 60 / 1000,
	.hdisplay = 2560,
	.hsync_start = 2560 + 32,
	.hsync_end = 2560 + 32 + 12,
	.htotal = 2560 + 32 + 12 + 38,
	.vdisplay = 1600,
	.vsync_start = 1600 + 20,
	.vsync_end = 1600 + 20 + 4,
	.vtotal = 1600 + 20 + 4 + 8,
	.type = DRM_MODE_TYPE_DRIVER,
};

static int tw220_get_modes(struct drm_panel *panel, struct drm_connector *connector)
{
	return drm_connector_helper_get_modes_fixed(connector, &tw220_mode);
}

static const struct drm_panel_funcs tw220_panel_funcs = {
	.prepare = tw220_prepare,
	.unprepare = tw220_unprepare,
	.get_modes = tw220_get_modes,
};

static int tw220_bl_update_status(struct backlight_device *bl)
{
	struct tw220_panel *ctx = bl_get_data(bl);
	struct mipi_dsi_multi_context dsi_ctx = { 0 };
	u16 brightness = backlight_get_brightness(bl);
	u8 data[] = { MIPI_DCS_SET_DISPLAY_BRIGHTNESS, brightness >> 8, brightness };

	mutex_lock(&ctx->dsi_lock);
	ctx->dsi[0]->mode_flags &= ~MIPI_DSI_MODE_LPM;
	ctx->dsi[1]->mode_flags &= ~MIPI_DSI_MODE_LPM;
	mipi_dsi_dual_dcs_write_buffer_multi(&dsi_ctx, ctx->dsi[0], ctx->dsi[1],
					     data, sizeof(data));
	ctx->dsi[0]->mode_flags |= MIPI_DSI_MODE_LPM;
	ctx->dsi[1]->mode_flags |= MIPI_DSI_MODE_LPM;
	mutex_unlock(&ctx->dsi_lock);

	return dsi_ctx.accum_err;
}

static const struct backlight_ops tw220_bl_ops = {
	.update_status = tw220_bl_update_status,
};

static int tw220_probe(struct mipi_dsi_device *dsi)
{
	static const struct backlight_properties props = {
		.type = BACKLIGHT_RAW,
		.brightness = 2047 * 80 / 100,
		.max_brightness = 2047,
	};
	struct mipi_dsi_device_info info = { .type = "TW220 DSI1", .channel = 0 };
	struct mipi_dsi_host *secondary_host;
	struct device *dev = &dsi->dev;
	struct device_node *secondary;
	struct tw220_panel *ctx;
	int i, ret;

	ctx = devm_drm_panel_alloc(dev, struct tw220_panel, panel,
				   &tw220_panel_funcs, DRM_MODE_CONNECTOR_DSI);
	if (IS_ERR(ctx))
		return PTR_ERR(ctx);

	mutex_init(&ctx->dsi_lock);

	ctx->supplies[0].supply = "vddio";
	ctx->supplies[1].supply = "avdd";
	ret = devm_regulator_bulk_get(dev, ARRAY_SIZE(ctx->supplies), ctx->supplies);
	if (ret)
		return dev_err_probe(dev, ret, "Failed to get regulators\n");

	ctx->elvdd = devm_regulator_get(dev, "elvdd");
	if (IS_ERR(ctx->elvdd))
		return dev_err_probe(dev, PTR_ERR(ctx->elvdd),
				     "Failed to get elvdd regulator\n");

	ctx->reset_gpio = devm_gpiod_get(dev, "reset", GPIOD_OUT_HIGH);
	if (IS_ERR(ctx->reset_gpio))
		return dev_err_probe(dev, PTR_ERR(ctx->reset_gpio),
				     "Failed to get reset GPIO\n");

	ctx->enable_gpio = devm_gpiod_get(dev, "enable", GPIOD_OUT_LOW);
	if (IS_ERR(ctx->enable_gpio))
		return dev_err_probe(dev, PTR_ERR(ctx->enable_gpio),
				     "Failed to get enable GPIO\n");

	ctx->mode_gpio = devm_gpiod_get(dev, "mode", GPIOD_OUT_LOW);
	if (IS_ERR(ctx->mode_gpio))
		return dev_err_probe(dev, PTR_ERR(ctx->mode_gpio),
				     "Failed to get mode GPIO\n");

	secondary = of_graph_get_remote_node(dev->of_node, 1, -1);
	if (!secondary)
		return dev_err_probe(dev, -EINVAL, "Missing secondary DSI link\n");

	secondary_host = of_find_mipi_dsi_host_by_node(secondary);
	if (!secondary_host) {
		of_node_put(secondary);
		return dev_err_probe(dev, -EPROBE_DEFER, "Cannot get secondary DSI host\n");
	}

	info.node = secondary;
	ctx->dsi[1] = devm_mipi_dsi_device_register_full(dev, secondary_host, &info);
	of_node_put(secondary);
	if (IS_ERR(ctx->dsi[1]))
		return dev_err_probe(dev, PTR_ERR(ctx->dsi[1]),
				     "Cannot register secondary DSI device\n");

	ctx->dsi[0] = dsi;
	mipi_dsi_set_drvdata(dsi, ctx);
	ctx->panel.prepare_prev_first = true;
	ctx->panel.backlight = devm_backlight_device_register(dev, dev_name(dev), dev,
							      ctx, &tw220_bl_ops, &props);
	if (IS_ERR(ctx->panel.backlight))
		return dev_err_probe(dev, PTR_ERR(ctx->panel.backlight),
				     "Failed to create backlight\n");

	ret = devm_drm_panel_add(dev, &ctx->panel);
	if (ret)
		return ret;

	for (i = 0; i < ARRAY_SIZE(ctx->dsi); i++) {
		ctx->dsi[i]->lanes = 4;
		ctx->dsi[i]->format = MIPI_DSI_FMT_RGB888;
		ctx->dsi[i]->mode_flags = MIPI_DSI_MODE_VIDEO |
					  MIPI_DSI_MODE_VIDEO_HSE |
					  MIPI_DSI_MODE_NO_EOT_PACKET |
					  MIPI_DSI_CLOCK_NON_CONTINUOUS |
					  MIPI_DSI_MODE_LPM;

		ret = devm_mipi_dsi_attach(dev, ctx->dsi[i]);
		if (ret)
			return dev_err_probe(dev, ret, "Failed to attach to DSI%d\n", i);
	}

	return 0;
}

static const struct of_device_id tw220_of_match[] = {
	{ .compatible = "ntmer,tw220-rm69380" },
	{ }
};
MODULE_DEVICE_TABLE(of, tw220_of_match);

static struct mipi_dsi_driver tw220_panel_driver = {
	.probe = tw220_probe,
	.driver = {
		.name = "panel-ntmer-tw220",
		.of_match_table = tw220_of_match,
	},
};
module_mipi_dsi_driver(tw220_panel_driver);

MODULE_DESCRIPTION("Ntmer TW220 RM69380 DSI panel driver");
MODULE_LICENSE("GPL");
