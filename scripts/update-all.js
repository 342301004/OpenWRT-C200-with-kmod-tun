function c200Text(en, zh) {
    return /^zh/i.test(document.documentElement.lang || L.env.lang || '') ? zh : en;
}

function c200Updates() {
    const rows = [];
    for (const name of Object.keys(packages.installed.pkgs).sort()) {
        const inst = packages.installed.pkgs[name];
        const avail = packages.available.pkgs[name];
        if (isPkgInstalled(inst) && avail && compareVersion(avail.version, inst.version) > 0)
            rows.push({ name, from: inst.version, to: avail.version });
    }
    return rows;
}

function c200UpdateAll(ev) {
    const btn = ev.currentTarget;
    if (isReadonlyView || btn.disabled) return;
    const t = c200Text;
    const notify = msg => ui.addNotification(null, E('p', {}, [document.createTextNode(msg)]));
    const msg = E('p', {class:'spinning'}, t('Updating package lists…', '正在刷新软件源…'));
    btn.disabled = true;
    ui.showModal(t('Update all', '全部更新'), [msg]);

    // Run the same command as Update lists, then await both indexes before comparing.
    return Promise.resolve().then(() =>
        fs.exec_direct('/usr/libexec/package-manager-call', ['update'], 'json')
    ).then(res => {
        if (!res || res.code !== 0)
            throw new Error(res && res.stderr || t('Package index update failed.', '软件源刷新失败。'));
        msg.textContent = t('Checking for updates…', '正在检查更新…');
        return downloadLists();
    }).then(data => {
        if (!data[1] || !data[2])
            throw new Error(t('Empty package list.', '软件列表为空。'));
        return updateLists(data);
    }).then(() => {
        if (!Object.keys(packages.available.pkgs).length || !Object.keys(packages.installed.pkgs).length)
            throw new Error(t('Could not read package lists.', '无法读取软件列表。'));
    }).finally(() => {
        ui.hideModal();
        btn.disabled = false;
    }).then(() => c200ReviewUpdates(btn, notify), err =>
        notify(t('Refresh failed. No packages installed. ', '刷新失败，未安装任何软件包。') + err.message)
    );
}

function c200ReviewUpdates(btn, notify) {
    const t = c200Text;
    const updates = c200Updates();
    const allowed = new Set('adguardhome htop btop nano nano-full vim-full vim-runtime jq tree file ncdu iperf3 iotop lsof strace tcpdump tcpdump-mini tmux screen zip unzip zstd luci-i18n-adguardhome-zh-cn luci-i18n-ttyd-zh-cn luci-i18n-tailscale-community-zh-cn luci-i18n-argon-config-zh-cn'.split(' '));
    const rows = updates.filter(row => allowed.has(row.name));
    const skipped = updates.length - rows.length;
    if (!rows.length && skipped) return notify(t('No independent app updates. Use firmware OTA for remaining packages.', '没有独立应用更新，其余软件包请使用固件 OTA。'));
    if (!rows.length) return notify(t('Package lists refreshed. No updates found.', '软件列表已刷新，未找到更新。'));
    const names = rows.map(row => row.name).join(' ');
    const start = rpc.declare({ object: 'c200ota', method: 'upgradeall', params: ['names', 'policy'], reject: true });
    const cancel = rpc.declare({ object: 'c200ota', method: 'cancelreboot', params: ['id'], reject: true });
    const reboot = E('input', {type:'checkbox', checked:'checked'});
    const progress = rpc.declare({ object: 'c200ota', method: 'progress', reject: true });
    const errors = {
        blocked: t('App plan blocked. Check apps.skipped and apps.plan or use firmware OTA.', '应用更新计划已阻止，请检查 apps.skipped 和 apps.plan 或使用固件 OTA。'),
        backup_failed: t('Config backup failed. Nothing installed.', '配置备份失败，未安装。'),
        restore_failed: t('Check config over SSH. Automatic reboot stopped.', '请通过 SSH 检查配置，已停止自动重启。'),
        busy: t('Package manager busy.', '软件管理器正忙。'),
        unsupported: t('apk unavailable.', 'apk 不可用。'),
        cancelled: t('Update finished. Reboot cancelled.', '更新完成，已取消重启。'),
        unchanged: t('No package changes detected. No reboot.', '未检测到软件包变更，不重启。'),
        reboot_failed: t('Update finished. Reboot failed. Check over SSH.', '更新完成，重启失败，请通过 SSH 检查。'),
        failed: t('Some packages may have changed. Check /tmp/c200-ota/apps.log.', '可能有部分软件已更新，请查阅 /tmp/c200-ota/apps.log。')
    };
    const unknown = t('Status unknown. Check /tmp/c200-ota/apps.status before retrying.', '状态未知，重试前请检查 /tmp/c200-ota/apps.status。');
    function finish(message) {
        ui.hideModal();
        btn.disabled = false;
        notify(message);
        return updateLists();
    }
    function run() {
        if (btn.disabled) return;
        btn.disabled = true;
        const msg = E('p', {class: 'spinning'}, t('Starting APK…', '正在启动 APK…'));
        ui.showModal(t('Update all', '全部更新'), [msg]);
        let attempts = 0, failures = 0, cancelButton;
        function countdown(id, seconds, detail) {
            if (!cancelButton) {
                cancelButton = E('button', {type:'button', class:'btn', click: () => {
                    cancelButton.disabled = true;
                    cancel(id).then(res => {
                        if (!res.cancelled) throw new Error();
                        cancelButton.textContent = t('Reboot cancelled', '重启已取消');
                    }).catch(() => {
                        cancelButton.disabled = false;
                        notify(t('Cancellation unconfirmed. Check the device.', '未确认取消，请检查设备状态。'));
                    });
                }}, t('Cancel reboot', '取消重启'));
                ui.showModal(t('Update finished', '更新完成'), [msg, cancelButton]);
            }
            msg.textContent = t('Device reboot in ', '设备将在 ') + seconds + t(' seconds.', ' 秒后重启。') + detail;
        }
        function watch(id) {
            window.setTimeout(function() {
                if (++attempts > 600) return finish(unknown);
                progress().then(function(result) {
                    failures = 0;
                    const parts = (result.state || '').split(' ');
                    if (parts[0] !== id)
                        return attempts < 6 ? watch(id) : finish(unknown);
                    const state = parts[1];
                    const detail = result.skipped ? t(' Skipped: ', ' 已跳过：') + result.skipped.trim().split(/\s+/).join(', ') : '';
                    if (state === 'done') return finish(t('APK finished. Refresh the list to check remaining updates.', 'APK 已执行完成，请刷新列表查看剩余更新。') + detail);
                    if (state === 'countdown') countdown(id, parts[2], detail);
                    if (state === 'rebooting') {
                        ui.hideModal();
                        notify(t('Reboot requested. Reconnect after startup.', '已请求重启，请在启动完成后重新连接。'));
                        return;
                    }
                    if (errors[state]) return finish(errors[state] + detail);
                    if (!result.busy) return finish(unknown);
                    if (state === 'installing') msg.textContent = t('Installing packages…', '正在安装软件包…');
                    watch(id);
                }, () => ++failures < 40 ? watch(id) : finish(unknown));
            }, 1500);
        }
        start(names, reboot.checked ? "reboot" : "manual").then(res => res.id ? watch(res.id) : finish(unknown), () => finish(unknown));
    }
    ui.showModal(t('Update all', '全部更新') + ' (' + rows.length + ')', [
        E('p', {}, t('Only listed apps passing dependency checks will upgrade. Excluded packages: ', '仅升级通过依赖检查的候选应用。已排除软件包数量：') + skipped),
        E('label', {}, [reboot, ' ', t('Reboot 30 seconds after successful changes. Closing this page will not cancel the reboot. Requires reboot permission.',
            '成功更新后 30 秒自动重启整机。关闭页面不会取消重启，需要重启权限。')]),
        E('pre', {style:'max-height:35vh;overflow:auto'}, [document.createTextNode(rows.map(row => row.name + '  ' + row.from + ' → ' + row.to).join('\n'))]),
        E('div', {class:'button-row'}, [
            E('button', {type:'button', class:'btn', click: () => ui.hideModal()}, _('Cancel')), ' ',
            E('button', {type:'button', class:'btn cbi-button-positive', click: run}, t('Update all', '全部更新'))
        ])
    ]);
}
