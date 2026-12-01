-- ============================================================
-- 账号登录故障诊断与修复
-- 用途：查明「登不上去」到底是账号不存在、密码不对，还是邮箱未验证
-- 用法：Supabase 后台 → SQL Editor → New query → 整段粘贴 → Run
-- 可重复执行，不会丢数据
-- ============================================================

-- ---------- 0. 准备密码加密函数（重置密码要用） ----------
create extension if not exists pgcrypto with schema extensions;

-- ---------- 1. 诊断：列出所有已注册账号 ----------
-- 跑完先看这张表：有没有 jcj330@aircanvas.app？
--   email_confirmed_at 为 null  → 邮箱没验证（会被触发器拦下，不该发生）
--   last_sign_in_at 为 null     → 这个账号从来没成功登录过
select
  email                         as 账号,
  case when email_confirmed_at is null then '未验证' else '已验证' end as 邮箱状态,
  to_char(created_at at time zone 'Asia/Shanghai', 'YYYY-MM-DD HH24:MI')     as 注册时间,
  coalesce(to_char(last_sign_in_at at time zone 'Asia/Shanghai', 'YYYY-MM-DD HH24:MI'), '从未登录') as 最后登录
from auth.users
order by created_at desc;

-- ---------- 2. 修复：重置 jcj330 的密码 ----------
-- 仅当账号存在时执行；不存在则跳过（下面第 3 步会提示你重新注册）
do $$
declare
  v_new_pwd text := 'aircanvas123';   -- ← 临时密码，登录后可自行修改
  v_uid     uuid;
begin
  select id into v_uid from auth.users where email = 'jcj330@aircanvas.app';

  if v_uid is null then
    raise notice '账号 jcj330@aircanvas.app 不存在 → 请到网页上点「立即注册」重新创建';
    return;
  end if;

  update auth.users
     set encrypted_password = extensions.crypt(v_new_pwd, extensions.gen_salt('bf')),
         email_confirmed_at = coalesce(email_confirmed_at, now()),
         updated_at         = now()
   where id = v_uid;

  -- 顺手确认 identity 记录存在（新项目用 auth.identities 存邮箱标识）
  insert into auth.identities (provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (
    v_uid::text, v_uid,
    jsonb_build_object('sub', v_uid::text, 'email', 'jcj330@aircanvas.app', 'email_verified', true),
    'email', now(), now(), now()
  )
  on conflict (provider_id, provider) do nothing;

  raise notice '已重置密码为 aircanvas123，账号 = jcj330';
end
$$;

-- ---------- 3. 复核：确认修复结果 ----------
select
  email as 账号,
  case when email_confirmed_at is null then '未验证' else '已验证，可登录' end as 状态,
  (encrypted_password is not null) as 密码已设置
from auth.users
where email = 'jcj330@aircanvas.app';
