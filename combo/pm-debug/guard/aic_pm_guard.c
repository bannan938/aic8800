// SPDX-License-Identifier: GPL-2.0
/*
 * aic_pm_guard - turns a hang during suspend or resume into a panic.
 *
 * A device callback that never returns during suspend/resume leaves nothing
 * behind: the consoles are suspended, user space is frozen, the hung task
 * detector is switched off for the duration, and kernels built without
 * CONFIG_DPM_WATCHDOG (Debian's) wait for ever. This module arms a timer when
 * a suspend begins and disarms it when the system is back. If the timer
 * fires, it logs where the blocked tasks are and panics, so that
 *   - the kernel log reaches pstore (efi-pstore or ramoops) and can be read
 *     after the reboot, and
 *   - with kernel.panic=N set, the machine reboots by itself.
 *
 * It can also be armed by hand for tests that do not go through a system
 * suspend:   echo 30 > /sys/module/aic_pm_guard/parameters/arm   (0 disarms)
 *
 * Debugging aid only. Do not load it on a machine where a slow but working
 * suspend must never be interrupted.
 */
#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/timer.h>
#include <linux/suspend.h>
#include <linux/sysrq.h>
#include <linux/jiffies.h>
#include <linux/version.h>

static unsigned int timeout = 90;
module_param(timeout, uint, 0644);
MODULE_PARM_DESC(timeout, "Seconds a suspend/resume cycle may spend awake before it counts as hung (default 90, 0 = do not watch suspends)");

static bool do_panic = true;
module_param_named(panic, do_panic, bool, 0644);
MODULE_PARM_DESC(panic, "Panic when the timer fires (default 1). 0 = only log the blocked tasks");

static struct timer_list guard_timer;
static const char *guard_what = "idle";

static void guard_fire(struct timer_list *t)
{
	pr_emerg("aic_pm_guard: '%s' did not finish in time, blocked tasks follow\n", guard_what);
	handle_sysrq('w');	/* tasks in uninterruptible sleep, with stacks */
	handle_sysrq('l');	/* what the CPUs are doing */
	if (do_panic)
		panic("aic_pm_guard: hang during %s", guard_what);
	pr_emerg("aic_pm_guard: panic=0, carrying on\n");
}

static void guard_arm(const char *what, unsigned int secs)
{
	guard_what = what;
	mod_timer(&guard_timer, jiffies + secs * HZ);
	pr_info("aic_pm_guard: armed for %u s (%s)\n", secs, what);
}

static void guard_disarm(void)
{
	if (timer_delete_sync(&guard_timer))
		pr_info("aic_pm_guard: disarmed (%s)\n", guard_what);
	guard_what = "idle";
}

/*
 * The timer runs on jiffies, which stand still while the machine really
 * sleeps: only the time spent awake on the way down and up is counted.
 */
static int guard_pm_notify(struct notifier_block *nb, unsigned long action, void *data)
{
	switch (action) {
	case PM_SUSPEND_PREPARE:
	case PM_HIBERNATION_PREPARE:
		if (timeout)
			guard_arm("system suspend/resume", timeout);
		break;
	case PM_POST_SUSPEND:
	case PM_POST_HIBERNATION:
		guard_disarm();
		break;
	}
	return NOTIFY_OK;
}

static struct notifier_block guard_nb = { .notifier_call = guard_pm_notify };

static int arm_set(const char *val, const struct kernel_param *kp)
{
	unsigned int secs;
	int ret = kstrtouint(val, 0, &secs);

	if (ret)
		return ret;
	if (secs > 3600)
		return -EINVAL;
	if (secs)
		guard_arm("manually armed test", secs);
	else
		guard_disarm();
	return 0;
}

static int arm_get(char *buf, const struct kernel_param *kp)
{
	return sysfs_emit(buf, "%d\n", timer_pending(&guard_timer));
}

static const struct kernel_param_ops arm_ops = { .set = arm_set, .get = arm_get };
module_param_cb(arm, &arm_ops, NULL, 0600);
MODULE_PARM_DESC(arm, "Write N to arm the guard for N seconds, 0 to disarm; reads 1 while armed");

static int __init guard_init(void)
{
	timer_setup(&guard_timer, guard_fire, 0);
	return register_pm_notifier(&guard_nb);
}

static void __exit guard_exit(void)
{
	unregister_pm_notifier(&guard_nb);
	timer_delete_sync(&guard_timer);
}

module_init(guard_init);
module_exit(guard_exit);
MODULE_LICENSE("GPL");
MODULE_DESCRIPTION("Panic with a usable log when suspend or resume hangs");
