-- DEVELOPMENT SEED ONLY. A few well-known fragrances so Discover isn't empty in dev.
-- Facts are from public sources and marked confidence 60; review before any production use.
-- Run in the Supabase SQL editor of the dev project, after the migrations.

insert into currencies (code, name, minor_units) values
  ('USD', 'US dollar', 2), ('EUR', 'Euro', 2), ('GBP', 'Pound sterling', 2),
  ('ZAR', 'South African rand', 2), ('AED', 'UAE dirham', 2)
on conflict do nothing;

insert into countries (code, name) values
  ('US', 'United States'), ('FR', 'France'), ('GB', 'United Kingdom'),
  ('ZA', 'South Africa'), ('AE', 'United Arab Emirates'), ('IT', 'Italy')
on conflict do nothing;

insert into brands (name, slug, country_code, status) values
  ('Dior', 'dior', 'FR', 'published'),
  ('Chanel', 'chanel', 'FR', 'published'),
  ('Creed', 'creed', 'FR', 'published'),
  ('Tom Ford', 'tom-ford', 'US', 'published'),
  ('Le Labo', 'le-labo', 'US', 'published'),
  ('Yves Saint Laurent', 'yves-saint-laurent', 'FR', 'published')
on conflict (slug) do nothing;

with f(brand, name, slug, year, family, perfumers) as (values
  ('dior', 'Sauvage', 'sauvage', 2015, 'Aromatic fougère', array['François Demachy']),
  ('chanel', 'N°5', 'no-5', 1921, 'Floral aldehydic', array['Ernest Beaux']),
  ('creed', 'Aventus', 'aventus', 2010, 'Chypre fruity', array['Olivier Creed', 'Erwin Creed']),
  ('tom-ford', 'Black Orchid', 'black-orchid', 2006, 'Oriental floral', array[]::text[]),
  ('le-labo', 'Santal 33', 'santal-33', 2011, 'Woody aromatic', array['Frank Voelkl']),
  ('yves-saint-laurent', 'Black Opium', 'black-opium', 2014, 'Oriental vanilla', array[]::text[]))
insert into fragrances (brand_id, name, slug, release_year, family, perfumers, status, confidence)
select b.id, f.name, f.slug, f.year, f.family, f.perfumers, 'published', 60
from f join brands b on b.slug = f.brand
on conflict (brand_id, slug) do nothing;

with n(fragrance, position, note) as (values
  ('sauvage', 'top', 'Bergamot'), ('sauvage', 'top', 'Pepper'),
  ('sauvage', 'heart', 'Lavender'), ('sauvage', 'heart', 'Geranium'),
  ('sauvage', 'base', 'Ambroxan'), ('sauvage', 'base', 'Cedar'),
  ('no-5', 'top', 'Aldehydes'), ('no-5', 'top', 'Neroli'), ('no-5', 'top', 'Ylang-ylang'),
  ('no-5', 'heart', 'Jasmine'), ('no-5', 'heart', 'Rose'), ('no-5', 'heart', 'Iris'),
  ('no-5', 'base', 'Vanilla'), ('no-5', 'base', 'Sandalwood'), ('no-5', 'base', 'Vetiver'),
  ('aventus', 'top', 'Pineapple'), ('aventus', 'top', 'Bergamot'), ('aventus', 'top', 'Blackcurrant'),
  ('aventus', 'heart', 'Birch'), ('aventus', 'heart', 'Patchouli'), ('aventus', 'heart', 'Jasmine'),
  ('aventus', 'base', 'Musk'), ('aventus', 'base', 'Oakmoss'), ('aventus', 'base', 'Ambergris'),
  ('black-orchid', 'top', 'Truffle'), ('black-orchid', 'top', 'Blackcurrant'),
  ('black-orchid', 'heart', 'Orchid'), ('black-orchid', 'heart', 'Spices'),
  ('black-orchid', 'base', 'Patchouli'), ('black-orchid', 'base', 'Vanilla'), ('black-orchid', 'base', 'Incense'),
  ('santal-33', 'top', 'Cardamom'), ('santal-33', 'top', 'Violet'),
  ('santal-33', 'heart', 'Iris'), ('santal-33', 'heart', 'Papyrus'),
  ('santal-33', 'base', 'Sandalwood'), ('santal-33', 'base', 'Cedar'), ('santal-33', 'base', 'Leather'),
  ('black-opium', 'top', 'Pear'), ('black-opium', 'top', 'Pink pepper'),
  ('black-opium', 'heart', 'Coffee'), ('black-opium', 'heart', 'Jasmine'),
  ('black-opium', 'base', 'Vanilla'), ('black-opium', 'base', 'Patchouli')),
ins as (
  insert into fragrance_notes (name) select distinct note from n on conflict (name) do nothing returning id)
insert into fragrance_note_links (fragrance_id, note_id, position, confidence)
select f.id, fn.id, n.position::note_position, 60
from n join fragrances f on f.slug = n.fragrance join fragrance_notes fn on fn.name = n.note
on conflict do nothing;
