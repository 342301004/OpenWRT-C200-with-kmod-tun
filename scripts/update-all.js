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
    const rows = c200Updates();
    if (!rows.length) return notify(t('Package lists refreshed. No updates found.', '软件列表已刷新，未找到更新。'));
    const names = rows.map(row => row.name).join(' ');
    const start = rpc.declare({ object: 'c200ota', method: 'upgradeall', params: ['names'], reject: true });
    const progress = rpc.declare({ object: 'c200ota', method: 'progress', reject: true });
    const errors = {
        blocked: t('Invalid package request.', '软件包请求无效。'),
        busy: t('Package manager busy.', '软件管理器正忙。'),
        unsupported: t('apk unavailable.', 'apk 不可用。'),
        service_unavailable: t('APK finished but a service is unavailable. Check /tmp/c200-ota/apps.log over SSH. Do not repeat the upgrade.', '软件包已更新，但有服务未恢复。请通过 SSH 查看 /tmp/c200-ota/apps.log，勿重复更新。'),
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
        let attempts = 0, failures = 0;
        function watch(id) {
            window.setTimeout(function() {
                if (++attempts > 600) return finish(unknown);
                progress().then(function(result) {
                    failures = 0;
                    const parts = (result.state || '').split(' ');
                    if (parts[0] !== id)
                        return attempts < 6 ? watch(id) : finish(unknown);
                    const state = parts[1];
                    if (state === 'done') return finish(t('APK finished. Refresh the list to check remaining updates.', 'APK 已执行完成，请刷新列表查看剩余更新。'));
                    if (errors[state]) return finish(errors[state]);
                    if (!result.busy) return finish(unknown);
                    if (state === 'installing') msg.textContent = t('Installing packages…', '正在安装软件包…');
                    if (state === 'recovering') msg.textContent = t('Checking services… Reconnect if prompted.', '正在检查服务，若提示登录请重新连接。');
                    watch(id);
                }, () => ++failures < 40 ? watch(id) : finish(unknown));
            }, 1500);
        }
        start(names).then(res => res.id ? watch(res.id) : finish(unknown), () => finish(unknown));
    }
    ui.showModal(t('Update all', '全部更新') + ' (' + rows.length + ')', [
        E('p', {}, t('Includes all pages and hidden matches. System and network updates may interrupt access or break the device. Updated services may restart and disconnect Tailscale. Back up first and use a local connection. No automatic rollback.',
            '包含所有分页和筛选隐藏的更新。系统和网络组件更新可能导致断网或系统无法启动。相关服务可能重启并断开 Tailscale。请先备份并在本地操作，无法自动回滚。')),
        E('pre', {style:'max-height:35vh;overflow:auto'}, [document.createTextNode(rows.map(row => row.name + '  ' + row.from + ' → ' + row.to).join('\n'))]),
        E('div', {class:'button-row'}, [
            E('button', {type:'button', class:'btn', click: () => ui.hideModal()}, _('Cancel')), ' ',
            E('button', {type:'button', class:'btn cbi-button-positive', click: run}, t('Update all', '全部更新'))
        ])
    ]);
}
