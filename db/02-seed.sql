INSERT INTO categories (slug,name_fr,name_ar,sort_order) VALUES
 ('sale','Salé','مالح',1),
 ('gateaux','Gâteaux','حلويات وغاتو',2),
 ('viennoiseries','Viennoiseries','فيينوزري',3),
 ('hlou-arbi','Hlou arbi','حلو عربي',4),
 ('chocolat','Chocolat','شوكولا',5),
 ('brunch','Brunch / Box','برانش',6);

INSERT INTO products (category_id,slug,name_fr,name_ar,description_fr,description_ar,tags,lead_time_hours,sort_order)
SELECT c.id,v.slug,v.nf,v.na,v.df,v.da,v.tags::text[],v.lead,v.ord FROM (VALUES
 ('sale','plateau-sale-mixte','Plateau salé mixte','طبق مالح مشكل','Mini quiches, feuilletés et canapés faits maison.','ميني كيش وفيوتي وكانابيه منزلية.','{best-seller}',48,1),
 ('sale','mini-quiches','Mini quiches','ميني كيش','Assortiment de mini quiches croustillantes.','تشكيلة ميني كيش مقرمشة.','{}',48,2),
 ('gateaux','gateau-anniversaire','Gâteau d''anniversaire','غاتو عيد ميلاد','Gâteau sur mesure, message personnalisé possible.','غاتو حسب الطلب مع رسالة مخصصة.','{nouveau}',72,1),
 ('gateaux','gateau-mariage','Gâteau de mariage','غاتو زفاف','Pièce montée élégante pour vos mariages.','قطعة مونتي أنيقة لحفلات الزفاف.','{}',96,2),
 ('viennoiseries','croissants-beurre','Croissants au beurre','كرواسون بالزبدة','Croissants feuilletés, pur beurre.','كرواسون هش بالزبدة.','{}',24,1),
 ('hlou-arbi','boite-hlou-arbi','Boîte hlou arbi','علبة حلو عربي','Assortiment de pâtisseries tunisiennes traditionnelles.','تشكيلة حلويات تونسية تقليدية.','{eid,best-seller}',72,1),
 ('hlou-arbi','makroudh','Makroudh','مقروض','Makroudh fourré aux dattes, fait maison.','مقروض بالتمر منزلي.','{eid}',72,2),
 ('chocolat','boite-chocolats','Boîte de chocolats','علبة شوكولا','Chocolats artisanaux assortis.','شوكولا حرفية متنوعة.','{}',48,1),
 ('brunch','box-brunch','Box brunch','بوكس برانش','Brunch complet salé et sucré pour partager.','برانش كامل مالح وحلو للمشاركة.','{nouveau}',48,1)
) AS v(cat,slug,nf,na,df,da,tags,lead,ord) JOIN categories c ON c.slug=v.cat;

INSERT INTO variants (product_id,label,price,unit)
SELECT p.id,v.label,v.price,v.unit FROM (VALUES
 ('plateau-sale-mixte','20 pièces',45,'plateau'),('plateau-sale-mixte','30 pièces',65,'plateau'),('plateau-sale-mixte','50 pièces',100,'plateau'),
 ('mini-quiches','Boîte de 12',18,'boîte'),('mini-quiches','Boîte de 24',34,'boîte'),
 ('gateau-anniversaire','8 parts',60,'gâteau'),('gateau-anniversaire','12 parts',85,'gâteau'),('gateau-anniversaire','20 parts',140,'gâteau'),
 ('gateau-mariage','3 étages',350,'pièce'),
 ('croissants-beurre','Boîte de 6',15,'boîte'),('croissants-beurre','Boîte de 12',28,'boîte'),
 ('boite-hlou-arbi','Boîte 500 g',30,'boîte'),('boite-hlou-arbi','Boîte 1 kg',55,'boîte'),
 ('makroudh','Boîte 500 g',25,'boîte'),
 ('boite-chocolats','Boîte de 16',40,'boîte'),
 ('box-brunch','Box 2 personnes',70,'box'),('box-brunch','Box 4 personnes',130,'box')
) AS v(slug,label,price,unit) JOIN products p ON p.slug=v.slug;

INSERT INTO settings (key,value) VALUES
 ('whatsapp_number','"21600000000"'),
 ('min_lead_hours','48'),
 ('orders_closed','false'),
 ('closed_message','"Les commandes sont momentanément fermées."'),
 ('announcement','"Commandes de fin d''année ouvertes"'),
 ('delivery_zones','["Sfax Ville","Sfax Nord","Sfax Sud","Sakiet Ezzit","Sakiet Eddaier","Autre"]'),
 ('address','"Sfax, Tunisie"'),
 ('instagram','"https://www.instagram.com/arts.cuisine"');

INSERT INTO reviews (author,body,rating) VALUES
 ('Sarra B.','Gâteau magnifique et délicieux, livré à l''heure !',5),
 ('Mehdi K.','Plateaux salés parfaits pour notre brunch de 40 personnes.',5),
 ('Ines T.','Le hlou arbi est comme celui de ma grand-mère.',5);
