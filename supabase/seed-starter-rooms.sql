-- Idempotent starter rooms for a new Liberty Chat deployment.
-- Requires the project owner account to exist in public.liberty_admins.
with owner as (
  select user_id from public.liberty_admins where role = 'owner' limit 1
),
seed(name, description, category) as (
  values
    ('Liberty Lounge', 'الغرفة الرسمية للتعارف والترحيب بأعضاء Liberty Chat.', 'social'),
    ('موسيقى Liberty', 'مساحة للاستماع والمشاركة الموسيقية مع الأصدقاء.', 'music'),
    ('ألعاب وتحديات', 'غرفة الألعاب والتحديات والتعارف بين اللاعبين.', 'games'),
    ('مجتمع عالمي', 'مساحة مفتوحة للتواصل مع أعضاء Liberty Chat من مختلف البلدان.', 'world')
)
insert into public.liberty_rooms(name, description, category, is_public, owner_id)
select seed.name, seed.description, seed.category, true, owner.user_id
from seed cross join owner
where not exists (
  select 1 from public.liberty_rooms r where lower(r.name) = lower(seed.name)
);
