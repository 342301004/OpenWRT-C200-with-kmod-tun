let c200Free = 0;

function c200Text(en, zh) {
    return /^zh/i.test(document.documentElement.lang || L.env.lang || '') ? zh : en;
}

// Keep the customized Software view and system dependencies in firmware OTA.
function c200Protected(name) {
    return /^(?:kernel|kmod-.*|base-files|busybox|apk.*|lib.*|musl.*|procd.*|ubox|ubus.*|uci|uci-.*|ucode.*|rpcd.*|uhttpd.*|luci|luci-base|luci-mod-.*|luci-lib-.*|luci-app-package-manager.*|luci-app-opkg|luci-compat|luci-light|luci-ssl.*|luci-theme-.*|cgi-io|dropbear|netifd|firewall.*|nftables.*|dnsmasq.*|odhcp.*|hostapd.*|wpad.*|iwinfo|wireless-regdb|wifi-scripts.*|tailscale.*|ttyd.*|luci-app-ttyd|luci-app-tailscale.*|fstools|mount-utils|block-mount|openwrt-keyring|ca-bundle|ca-certificates|openssl-util|curl|jsonfilter|jshn|flock|usign)$/.test(name);
}

function c200Updates() {
    const rows = [];
    for (const name of Object.keys(packages.installed.pkgs).sort()) {
        const inst = packages.installed.pkgs[name];
        const avail = packages.available.pkgs[name];
        if (isPkgInstalled(inst) && avail && compareVersion(avail.version, inst.version) > 0)
            rows.push({ name, from: inst.version, to: avail.version, bytes: Number(avail.installsize || avail.size || 0) });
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
    const rows = [], skipped = [];
    for (const row of c200Updates()) {
        if (c200Protected(row.name))
            skipped.push(row.name);
        else
            rows.push(row);
    }
    const notice = t('Skipped for firmware OTA', '已跳过，请通过固件 OTA 更新') + ' (' + skipped.length + ') — ' + skipped.join(', ');
    if (!rows.length) return notify(skipped.length ? notice : t('Package lists refreshed. No updates found.', '软件列表已刷新，未找到更新。'));
    const estimated = rows.reduce((sum, row) => sum + row.bytes, 0);
    if (c200Free && estimated + 8 * 1024 * 1024 > c200Free)
        return notify(t('Insufficient disk space for this batch.', '空间不足，无法安装整批更新。'));
    const names = rows.map(row => row.name).join(' ');
    const start = rpc.declare({ object: 'c200ota', method: 'upgradeall', params: ['names'], reject: true });
    const progress = rpc.declare({ object: 'c200ota', method: 'progress', reject: true });
    const errors = {
        protected: t('Protected packages require firmware OTA. Reload Software before retrying.', '受保护的软件包需要固件 OTA，请刷新软件页面后重试。'),
        blocked: t('Unexpected package operation or dependency. Check /tmp/c200-ota/apps.plan.', '依赖或软件包计划异常，请检查 /tmp/c200-ota/apps.plan。内核变更请使用固件升级。'),
        simulation: t('APK simulation failed. Check apps.plan or apps.recheck in /tmp/c200-ota.', 'APK 模拟失败，请检查 /tmp/c200-ota 下的 apps.plan 或 apps.recheck。'),
        changed: t('Package plan changed on recheck. Nothing installed.', '复核时更新计划发生变化，未执行安装。'),
        space: t('At least 64 MiB free overlay space required.', '可写分区至少需要 64 MiB 可用空间。'),
        busy: t('Package manager busy.', '软件管理器正忙。'),
        unsupported: t('apk unavailable.', 'apk 不可用。'),
        management: t('Packages updated but a management service did not recover. Check apps.log over SSH.', '软件包已更新，但管理服务未恢复，请通过 SSH 检查 apps.log。'),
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
        const msg = E('p', {class: 'spinning'}, t('Checking dependencies…', '正在检查依赖…'));
        ui.showModal(t('Update all', '全部更新'), [msg]);
        let attempts = 0;
        function watch(id) {
            window.setTimeout(function() {
                progress().then(function(result) {
                    const parts = (result.state || '').split(' ');
                    if (++attempts > 600) return finish(unknown);
                    if (parts[0] !== id)
                        return attempts < 6 ? watch(id) : finish(unknown);
                    const state = parts[1];
                    const detail = parts.slice(2).join(' ').trim();
                    if (state === 'blocked') return finish(errors.blocked + (detail ? ' ' + detail : ''));
                    const skippedText = detail ? t(' Omitted by APK: ', ' APK 未计划升级的包：') + detail : '';
                    if (state === 'unchanged') return finish(t('No packages to upgrade.', '没有可升级的软件包。') + skippedText);
                    if (state === 'done') return finish(t('Package updates completed.', '软件包更新完成。') + skippedText);
                    if (errors[state]) return finish(errors[state] + skippedText);
                    if (!result.busy) return finish(unknown);
                    if (state === 'installing') msg.textContent = t('Installing packages…', '正在安装软件包…');
                    watch(id);
                }, () => finish(unknown));
            }, 1500);
        }
        start(names).then(res => res.id ? watch(res.id) : finish(unknown), () => finish(unknown));
    }
    ui.showModal(t('Update all', '全部更新') + ' (' + rows.length + ')', [
        E('p', {}, t('Includes all pages and hidden matches. System and network updates may interrupt access or break the device. Back up first and use a local connection. No automatic rollback.',
            '包含所有分页和筛选隐藏的更新。系统和网络组件更新可能导致断网或系统无法启动。请先备份并在本地操作，无法自动回滚。')),
        ...(skipped.length ? [E('p', {style:'overflow-wrap:anywhere'}, [document.createTextNode(notice)])] : []),
        E('pre', {style:'max-height:35vh;overflow:auto'}, [document.createTextNode(rows.map(row => row.name + '  ' + row.from + ' → ' + row.to).join('\n'))]),
        E('div', {class:'button-row'}, [
            E('button', {type:'button', class:'btn', click: () => ui.hideModal()}, _('Cancel')), ' ',
            E('button', {type:'button', class:'btn cbi-button-positive', click: run}, t('Update all', '全部更新'))
        ])
    ]);
}
