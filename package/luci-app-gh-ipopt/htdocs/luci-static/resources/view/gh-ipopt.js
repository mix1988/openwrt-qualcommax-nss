/* SPDX-License-Identifier: MIT
 *
 * luci-app-gh-ipopt — GitHub 主站 IP 优选
 */
'use strict';
'require view';
'require form';
'require ui';
'require fs';

const PROG = '/usr/sbin/gh-ipopt';

function run(args, title) {
	ui.showModal(title, [ E('p', { 'class': 'spinning' }, _('正在探测，最多约 1 分钟…')) ]);
	return fs.exec(PROG, args).then(res => {
		const out = ((res.stdout || '') + '\n' + (res.stderr || '')).trim();
		ui.showModal(title, [
			E('pre', {
				'style': 'margin:0;padding:12px;background:#22262e;color:#d6e0f0;border-radius:6px;' +
				         'font-family:ui-monospace,Consolas,monospace;font-size:12px;line-height:1.5;' +
				         'white-space:pre;overflow:auto;max-height:62vh'
			}, out || _('（无输出）')),
			E('div', { 'style': 'margin-top:12px;text-align:right' },
				E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('关闭')))
		]);
		return res;
	}).catch(e => {
		ui.showModal(_('执行失败'), [
			E('p', { 'style': 'color:#a33' }, String((e && e.message) || e)),
			E('div', { 'style': 'margin-top:12px;text-align:right' },
				E('button', { 'class': 'btn cbi-button', 'click': ui.hideModal }, _('关闭')))
		]);
	});
}

return view.extend({
	load() {
		return Promise.all([
			fs.exec(PROG, ['status']).catch(() => null),
			fs.read('/etc/config/gh-ipopt').catch(() => null)
		]);
	},

	render(data) {
		const st = data[0], conf = data[1] || '';
		const pinned = (conf.match(/option pinned '([^']*)'/) || [,''])[1].trim();
		const enabledNow = /option enabled '1'/.test(conf);

		let m, s, o;

		m = new form.Map('gh-ipopt', _('GitHub IP 优选'),
			_('GitHub 各前端有多个 IP。实测发现：<b>网通/移动等线路常把 <code>github.com</code> ' +
			  '解析到一个不可达的 IP</b>，导致网页打不开、Release 下载失败。' +
			  '本功能会探测所有候选 IP，把最快且稳定的写入 <code>dnsmasq</code>，' +
			  '<b>无需在客户端做任何设置</b>。'));

		/* ============ 1. 总开关 ============ */
		s = m.section(form.NamedSection, 'main', 'gh-ipopt', _('总开关'));
		s.anonymous = true;

		o = s.option(form.Flag, 'enabled', _('启用 IP 优选'),
			_('<b>关闭时</b>会把自己写入 <code>dnsmasq</code> 的所有条目删除，' +
			  '完全回到「跟随上级 DNS」的默认状态，不残留任何配置。'));
		o.rmempty = false;
		o.default = '1';

		o = s.option(form.DummyValue, '_state', _('当前状态'));
		o.rawhtml = true;
		o.cfgvalue = () => {
			const items = pinned ? pinned.split(/\s+/).filter(Boolean) : [];
			const rows = items.map(it => E('div', {
				'style': 'font-family:ui-monospace,Consolas,monospace;font-size:12px;color:#3d4f6b;padding:2px 0'
			}, it));
			return E('div', {}, [
				E('span', {
					'style': 'display:inline-block;padding:3px 10px;border-radius:11px;font-size:12px;color:#fff;' +
					         'background:' + (enabledNow ? '#2dce89' : '#8898aa')
				}, enabledNow ? _('已启用') : _('已关闭')),
				E('div', { 'style': 'margin-top:10px;font-size:12px;color:#8898aa' },
					items.length ? _('当前固定条目：') : _('尚无固定条目 —— 请点下方「探测并应用」')),
				E('div', { 'style': 'margin-top:4px' }, rows)
			]);
		};

		/* ============ 2. 参数 ============ */
		s = m.section(form.NamedSection, 'main', 'gh-ipopt', _('参数'));
		s.anonymous = true;

		o = s.option(form.ListValue, 'interval', _('定时重新探测'),
			_('可用 IP 会随时间变化（有的 IP 会被临时干扰），定期重测可自动切换。'));
		o.value('0',  _('不启用'));
		o.value('6',  _('每 6 小时'));
		o.value('12', _('每 12 小时'));
		o.value('24', _('每 24 小时'));
		o.default = '12';

		o = s.option(form.Value, 'timeout', _('单 IP 探测超时（秒）'),
			_('每个 IP 最多等这么久。范围 2~20。'));
		o.datatype = 'range(2,20)';
		o.default = '6';

		o = s.option(form.Flag, 'use_doh', _('DoH 动态发现新 IP'),
			_('<b>推荐开启。</b>通过 <code>doh.pub</code> / <code>1.12.12.12</code> 查询 GitHub 当前的 A 记录并加入候选。<br>' +
			  '这样即使 GitHub 换了 IP 段，也能自动发现，不需要改任何配置。<br>' +
			  '关闭后仍保留「默认池 + 自定义 IP」两路平行参与。'));
		o.rmempty = false;
		o.default = '1';

		/* ============ 2b. 自定义 IP ============ */
		s = m.section(form.NamedSection, 'main', 'gh-ipopt', _('自定义 IP'),
			_('在默认池之外<b>额外维护</b> GitHub IP 的地方，不受内置池限制。<br>' +
			  '与默认池<b>平行</b>参与择优 —— 谁的延迟更低、响应更快，就用谁。'));

		o = s.option(form.DynamicList, 'extra_ips', _('额外维护的 IP（与默认池平行参与择优）'),
			_('这些 IP 会和「默认池」「DoH 发现」的结果一起测速择优，<b>谁快用谁</b>。<br>' +
			  '两个用处：<br>' +
			  '① 默认池里某些 IP 在你这儿不通时，你的 IP 可以直接顶上；<br>' +
			  '② <b>默认池整体失效时，仍会自动切到你的 IP —— 不必等固件升级</b>，开箱即用。<br>' +
			  '格式 <code>域名=IP</code>，一行一条；同一域名可写多个，逗号分隔。<br>' +
			  '例：<code>github.com=20.27.177.113,20.205.243.166</code><br>' +
			  '可填域名：<code>github.com</code> / <code>api.github.com</code> / ' +
			  '<code>codeload.github.com</code> / <code>objects.githubusercontent.com</code>'));
		o.datatype = 'string';
		o.placeholder = 'github.com=20.27.177.113,20.205.243.166';

		o = s.option(form.DynamicList, 'custom_pin', _('强制使用（唯一能跳过择优的方式）'),
			_('<b>优先级最高，设了就完全不听探测结果。</b><br>' +
			  '格式 <code>域名=IP</code>；写多个时取第一个。<br>' +
			  '⚠️ 只在「你确认这个 IP 一定可用」时用，否则不如让程序自己择优。'));
		o.datatype = 'string';
		o.placeholder = 'github.com=20.27.177.113';

		o = s.option(form.Button, '_act_pool', ' ');
		o.inputtitle = _('查看当前候选池（各路来源明细）');
		o.inputstyle = 'neutral';
		o.onclick = (ev) => { ev.preventDefault(); return run(['pool'], _('当前候选池')); };

		o = s.option(form.Button, '_act_pool', ' ');
		o.inputtitle = _('查看当前候选池（含 DoH 发现与自定义）');
		o.inputstyle = 'neutral';
		o.onclick = (ev) => { ev.preventDefault(); return run(['pool'], _('当前候选池')); };

		/* ============ 3. 操作 ============ */
		s = m.section(form.NamedSection, 'main', 'gh-ipopt', _('操作'));
		s.anonymous = true;
		s.description = _('「探测并应用」会遍历 13+5+3+4 个候选 IP（每个测两次判抖动），约需 30~60 秒。');

		o = s.option(form.Button, '_act_probe', ' ');
		o.inputtitle = _('仅探测（不写入配置）');
		o.inputstyle = 'neutral';
		o.onclick = (ev) => { ev.preventDefault(); return run(['probe'], _('探测结果')); };

		o = s.option(form.Button, '_act_apply', ' ');
		o.inputtitle = _('探测并应用（推荐）');
		o.inputstyle = 'apply';
		o.onclick = (ev) => {
			ev.preventDefault();
			return run(['apply'], _('探测并应用')).then(() =>
				ui.addNotification(null, E('p', {}, _('已应用，刷新页面可看到新的固定条目')), 'info'));
		};

		o = s.option(form.Button, '_act_revert', ' ');
		o.inputtitle = _('清除固定（恢复默认 DNS）');
		o.inputstyle = 'reset';
		o.onclick = (ev) => {
			ev.preventDefault();
			return run(['revert'], _('清除结果')).then(() =>
				ui.addNotification(null, E('p', {}, _('已恢复为跟随上级 DNS')), 'info'));
		};

		/* ============ 4. 说明 ============ */
		s = m.section(form.NamedSection, 'main', 'gh-ipopt', _('原理与限制'));
		s.anonymous = true;

		o = s.option(form.DummyValue, '_note', _('说明'));
		o.rawhtml = true;
		o.cfgvalue = () => E('div', {
			'style': 'font-size:12.5px;line-height:1.8;color:#5a6b85'
		}, [
			E('p', { 'style': 'margin:0 0 6px' },
				_('· 只写 <code>dnsmasq</code> 的 <code>address</code> 选项，不改 <code>/etc/hosts</code>，不改防火墙')),
			E('p', { 'style': 'margin:0 0 6px' },
				_('· 只影响 <code>github.com</code> / <code>api.github.com</code> / <code>codeload.github.com</code> ' +
				  '/ <code>objects.githubusercontent.com</code> 四个域名，其余域名完全不受影响')),
			E('p', { 'style': 'margin:0 0 6px' },
				_('· <b>候选 IP 三路平行</b>：默认池、自定义 IP、DoH 发现 一起测速，' +
				  '<b>延迟最低的胜出</b>，谁都不覆盖谁')),
			E('p', { 'style': 'margin:0 0 6px' },
				_('· <b>默认池失效也能用</b>：只要「自定义 IP」里有可用 IP，就会自动切过去，' +
				  '不需要等固件升级 —— 开箱即用，不满意的可自行补充')),
			E('p', { 'style': 'margin:0 0 6px' },
				_('· 唯一能跳过择优的是「强制使用」<code>custom_pin</code>；一般不需要用它')),
			E('p', { 'style': 'margin:0 0 6px' },
				_('· 关闭或点「清除固定」会删掉自己写的全部条目，dnsmasq 恢复默认')),
			E('p', { 'style': 'margin:0 0 6px' },
				_('· 客户端需等 DNS TTL 过期或重连才生效')),
			E('p', { 'style': 'margin:0;color:#8a6116' },
				_('⚠️ 干扰是间歇性的（同一 IP 有时通有时不通），优选能大幅改善但无法保证 100% 可用。' +
				  '若某个 IP 在你这儿长期不通，它会在下次重测时被自动淘汰。'))
		]);

		return m.render();
	}
});
