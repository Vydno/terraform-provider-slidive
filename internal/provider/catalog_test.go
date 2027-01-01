package provider

import (
	"strings"
	"testing"
)

func TestParseRef(t *testing.T) {
	cases := []struct {
		ref, cloud, firstKey, name string
		meta                       map[string]string
	}{
		{"arn:aws:rds:eu-central-1:111122223333:db:orders", "aws", "aws:rds:db", "orders",
			map[string]string{"region": "eu-central-1", "account": "111122223333"}},
		{"arn:aws:s3:::shop-assets", "aws", "aws:s3", "shop-assets", nil},
		{"arn:aws:sqs:eu-central-1:111122223333:orders-queue", "aws", "aws:sqs", "orders-queue", nil},
		{"arn:aws:elasticloadbalancing:eu-central-1:111122223333:loadbalancer/app/shop-alb/50dc6c495c0c9188", "aws",
			"aws:elasticloadbalancing:loadbalancer", "shop-alb", nil},
		{"arn:aws:ecs:eu-central-1:111122223333:service/shop/orders-api", "aws", "aws:ecs:service", "orders-api", nil},
		{"arn:aws:apigateway:eu-central-1::/restapis/a1b2c3", "aws", "aws:apigateway:restapis", "a1b2c3", nil},
		{"nat-0a1b2c3d4e5f60718", "aws", "aws:ec2:natgateway", "nat-0a1b2c3d4e5f60718", nil},
		{"/subscriptions/0000-1111/resourceGroups/rg-shop/providers/Microsoft.Network/virtualNetworks/vnet-shop/subnets/app",
			"azure", "azure:microsoft.network/virtualnetworks/subnets", "app", map[string]string{"resource_group": "rg-shop", "subscription": "0000-1111"}},
		{"/subscriptions/0000-1111/resourceGroups/rg-shop", "azure", "azure:resourcegroups", "rg-shop", nil},
		{"projects/shop-prod/regions/europe-west3/subnetworks/app", "gcp", "gcp:subnetworks", "app",
			map[string]string{"project": "shop-prod", "region": "europe-west3"}},
		{"https://sqladmin.googleapis.com/sql/v1beta4/projects/shop-prod/instances/orders", "gcp", "gcp:sqladmin:instances", "orders", nil},
		{"https://www.googleapis.com/compute/v1/projects/shop-prod/zones/europe-west3-a/instances/vm-1", "gcp", "gcp:compute:instances", "vm-1",
			map[string]string{"zone": "europe-west3-a"}},
		{"https://www.googleapis.com/storage/v1/b/shop-assets", "gcp", "gcp:storage:b", "shop-assets", nil},
	}
	for _, tc := range cases {
		p, ok := ParseRef(tc.ref)
		if !ok {
			t.Errorf("%s: not parsed", tc.ref)
			continue
		}
		if p.Cloud != tc.cloud || p.Keys[0] != tc.firstKey || p.Name != tc.name {
			t.Errorf("%s: got cloud=%s keys=%v name=%s", tc.ref, p.Cloud, p.Keys, p.Name)
		}
		for k, v := range tc.meta {
			if p.Meta[k] != v {
				t.Errorf("%s: meta[%s]=%q want %q", tc.ref, k, p.Meta[k], v)
			}
		}
	}
	for _, opaque := range []string{"023e105f4ecef8ad9ca31a8372d0c353", "orders/orders-api", "", "arn:aws"} {
		if _, ok := ParseRef(opaque); ok {
			t.Errorf("%q must not be parsed", opaque)
		}
	}
}

func TestResolveBuiltin(t *testing.T) {
	cat, err := BuiltinCatalog()
	if err != nil {
		t.Fatal(err)
	}
	cases := []struct {
		ref, typ                    string
		cloud, service, kind, gkind string
	}{
		{"arn:aws:rds:eu-central-1:1:db:orders", "", "aws", "RDS", "database", ""},
		{"/subscriptions/x/resourceGroups/rg/providers/Microsoft.Sql/servers/s/databases/d", "", "azure", "Azure SQL", "database", ""},
		{"/subscriptions/x/resourceGroups/rg/providers/Microsoft.Network/virtualNetworks/v", "", "azure", "VNet", "", "network"},
		{"arn:aws:ec2:eu-central-1:1:vpc/vpc-0a1b2c3d", "", "aws", "VPC", "", "network"},
		{"projects/p/global/networks/main", "", "gcp", "VPC network", "", "network"},
		{"", "cloudflare_zone", "cloudflare", "Zone", "dns", ""},
		{"projects/p/locations/l/clusters/shop", "", "gcp", "GKE", "service", "cluster"},
		{"", "kubernetes_deployment_v1", "k8s", "Deployment", "service", "cluster"},
		// explicit type wins over the ref (function app shares the web app's Azure type)
		{"/subscriptions/x/resourceGroups/rg/providers/Microsoft.Web/sites/fn", "azurerm_linux_function_app", "azure", "Functions", "function", ""},
		// unknown type of a known provider: wildcard gives the cloud only
		{"", "cloudflare_something_new", "cloudflare", "", "", ""},
	}
	for _, tc := range cases {
		r := cat.Resolve(tc.ref, tc.typ)
		if r.Cloud != tc.cloud || r.Service != tc.service || r.Kind != tc.kind || r.GroupKind != tc.gkind {
			t.Errorf("%s %s: got %+v", tc.ref, tc.typ, r)
		}
	}
	if r := cat.Resolve("", "cloudflare_something_new"); r.Matched {
		t.Error("wildcard-only match must not count as recognised")
	}
}

// Analytics and data services: every entry resolves by type, and by ref where
// the id tells the service apart.
func TestResolveDataServices(t *testing.T) {
	cat, err := BuiltinCatalog()
	if err != nil {
		t.Fatal(err)
	}
	aws := func(service, resource string) string { return "arn:aws:" + service + ":eu-central-1:1:" + resource }
	azure := func(path string) string { return "/subscriptions/x/resourceGroups/rg/providers/Microsoft." + path }
	gcp := func(api, path string) string { return "https://" + api + ".googleapis.com/v1/projects/p/" + path }
	cases := []struct {
		cloud, service, kind string
		types, refs          []string
	}{
		{"aws", "OpenSearch", "database", []string{"aws_opensearch_domain", "aws_elasticsearch_domain"}, []string{aws("es", "domain/logs")}},
		{"aws", "OpenSearch Serverless", "database", []string{"aws_opensearchserverless_collection"}, []string{aws("aoss", "collection/a1b2")}},
		{"aws", "Redshift", "database", []string{"aws_redshift_cluster"}, []string{aws("redshift", "cluster:dwh")}},
		{"aws", "Redshift Serverless", "database", []string{"aws_redshiftserverless_workgroup", "aws_redshiftserverless_namespace"},
			[]string{aws("redshift-serverless", "workgroup/a1b2"), aws("redshift-serverless", "namespace/a1b2")}},
		{"aws", "DocumentDB", "database", []string{"aws_docdb_cluster"}, nil},
		{"aws", "Neptune", "database", []string{"aws_neptune_cluster"}, nil},
		{"aws", "Aurora DSQL", "database", []string{"aws_dsql_cluster"}, []string{aws("dsql", "cluster/a1b2")}},
		{"aws", "Keyspaces", "database", []string{"aws_keyspaces_table"}, []string{aws("cassandra", "/keyspace/shop/table/orders")}},
		{"aws", "Timestream", "database", []string{"aws_timestreamwrite_database"}, []string{aws("timestream", "database/metrics")}},
		{"aws", "MemoryDB", "database", []string{"aws_memorydb_cluster"}, []string{aws("memorydb", "cluster/sessions")}},
		{"aws", "Glue Data Catalog", "database", []string{"aws_glue_catalog_database"}, []string{aws("glue", "database/lake")}},
		{"aws", "Glue job", "service", []string{"aws_glue_job"}, []string{aws("glue", "job/load")}},
		{"aws", "Glue crawler", "service", []string{"aws_glue_crawler"}, []string{aws("glue", "crawler/raw")}},
		{"aws", "Athena", "service", []string{"aws_athena_workgroup"}, []string{aws("athena", "workgroup/analysts")}},
		{"aws", "EMR", "service", []string{"aws_emr_cluster"}, []string{aws("elasticmapreduce", "cluster/j-1")}},
		{"aws", "EMR Serverless", "service", []string{"aws_emrserverless_application"}, []string{aws("emr-serverless", "/applications/a1b2")}},
		{"aws", "Managed Flink", "service", []string{"aws_kinesisanalyticsv2_application"}, []string{aws("kinesisanalytics", "application/clicks")}},
		{"aws", "MWAA", "service", []string{"aws_mwaa_environment"}, []string{aws("airflow", "environment/etl")}},
		{"aws", "DMS", "service", []string{"aws_dms_replication_instance", "aws_dms_replication_task"},
			[]string{aws("dms", "rep:A1"), aws("dms", "task:A1")}},
		{"aws", "AppFlow", "service", []string{"aws_appflow_flow"}, []string{aws("appflow", "flow/crm")}},
		{"aws", "ElastiCache", "cache", []string{"aws_elasticache_cluster", "aws_elasticache_serverless_cache"}, []string{aws("elasticache", "serverlesscache:c")}},
		{"aws", "DAX", "cache", []string{"aws_dax_cluster"}, []string{aws("dax", "cache/orders")}},
		{"aws", "S3 Tables", "storage", []string{"aws_s3tables_table_bucket"}, []string{aws("s3tables", "bucket/lake")}},
		{"aws", "MSK", "queue", []string{"aws_msk_cluster", "aws_msk_serverless_cluster"}, []string{aws("kafka", "cluster/events/uuid")}},
		{"aws", "MSK Connect", "service", []string{"aws_mskconnect_connector"}, []string{aws("kafkaconnect", "connector/sink/uuid")}},
		{"aws", "Amazon MQ", "queue", []string{"aws_mq_broker"}, []string{aws("mq", "broker:orders:b-1")}},
		{"aws", "Data Firehose", "queue", []string{"aws_kinesis_firehose_delivery_stream"}, []string{aws("firehose", "deliverystream/logs")}},

		{"azure", "SQL Managed Instance", "database", []string{"azurerm_mssql_managed_instance"}, []string{azure("Sql/managedInstances/s")}},
		{"azure", "MySQL", "database", []string{"azurerm_mysql_flexible_server"}, []string{azure("DBforMySQL/flexibleServers/s")}},
		{"azure", "Synapse", "database", []string{"azurerm_synapse_workspace", "azurerm_synapse_sql_pool"},
			[]string{azure("Synapse/workspaces/w"), azure("Synapse/workspaces/w/sqlPools/p")}},
		{"azure", "Synapse Spark", "service", []string{"azurerm_synapse_spark_pool"}, []string{azure("Synapse/workspaces/w/bigDataPools/p")}},
		{"azure", "Data Explorer", "database", []string{"azurerm_kusto_cluster", "azurerm_kusto_database"},
			[]string{azure("Kusto/clusters/c"), azure("Kusto/clusters/c/databases/d")}},
		{"azure", "AI Search", "database", []string{"azurerm_search_service"}, []string{azure("Search/searchServices/s")}},
		{"azure", "HDInsight HBase", "database", []string{"azurerm_hdinsight_hbase_cluster"}, nil}, //nolint:misspell // HDInsight is the Azure name
		{"azure", "HDInsight Kafka", "queue", []string{"azurerm_hdinsight_kafka_cluster"}, nil},    //nolint:misspell // HDInsight is the Azure name
		{"azure", "HDInsight", "service", []string{"azurerm_hdinsight_hadoop_cluster", "azurerm_hdinsight_spark_cluster", "azurerm_hdinsight_interactive_query_cluster"}, //nolint:misspell // HDInsight is the Azure name
			[]string{azure("HDInsight/clusters/c")}},
		{"azure", "Databricks", "service", []string{"azurerm_databricks_workspace"}, []string{azure("Databricks/workspaces/w")}},
		{"azure", "Data Factory", "service", []string{"azurerm_data_factory"}, []string{azure("DataFactory/factories/f")}},
		{"azure", "Stream Analytics", "service", []string{"azurerm_stream_analytics_job"}, []string{azure("StreamAnalytics/streamingJobs/j")}},
		{"azure", "Redis cache", "cache", []string{"azurerm_redis_cache", "azurerm_managed_redis", "azurerm_redis_enterprise_cluster"},
			[]string{azure("Cache/redis/r"), azure("Cache/redisEnterprise/r")}},
		{"azure", "Storage account", "storage", []string{"azurerm_storage_account"}, []string{azure("Storage/storageAccounts/a")}},
		{"azure", "Blob container", "storage", []string{"azurerm_storage_container"}, []string{azure("Storage/storageAccounts/a/blobServices/default/containers/c")}},
		{"azure", "Data Lake Storage", "storage", []string{"azurerm_storage_data_lake_gen2_filesystem"}, nil},
		{"azure", "Storage queue", "queue", []string{"azurerm_storage_queue"}, []string{azure("Storage/storageAccounts/a/queueServices/default/queues/q")}},
		{"azure", "Service Bus", "queue", []string{"azurerm_servicebus_namespace", "azurerm_servicebus_queue", "azurerm_servicebus_topic", "azurerm_servicebus_subscription"},
			[]string{azure("ServiceBus/namespaces/n/queues/q"), azure("ServiceBus/namespaces/n/topics/t/subscriptions/s")}},
		{"azure", "Event Hubs", "queue", []string{"azurerm_eventhub_namespace", "azurerm_eventhub"}, []string{azure("EventHub/namespaces/n/eventhubs/h")}},
		{"azure", "Event Grid", "queue", []string{"azurerm_eventgrid_topic", "azurerm_eventgrid_system_topic", "azurerm_eventgrid_domain", "azurerm_eventgrid_namespace"},
			[]string{azure("EventGrid/topics/t"), azure("EventGrid/systemTopics/t"), azure("EventGrid/domains/d"), azure("EventGrid/namespaces/n")}},

		{"gcp", "BigQuery", "database", []string{"google_bigquery_dataset", "google_bigquery_table"}, []string{
			"https://bigquery.googleapis.com/bigquery/v2/projects/p/datasets/d",
			"https://bigquery.googleapis.com/bigquery/v2/projects/p/datasets/d/tables/t",
			"https://www.googleapis.com/bigquery/v2/projects/p/datasets/d",
			"https://www.googleapis.com/bigquery/v2/projects/p/datasets/d/tables/t",
		}},
		{"gcp", "Bigtable", "database", []string{"google_bigtable_instance", "google_bigtable_table"},
			[]string{gcp("bigtableadmin", "instances/i"), gcp("bigtableadmin", "instances/i/tables/t")}},
		{"gcp", "Spanner", "database", []string{"google_spanner_instance", "google_spanner_database"},
			[]string{gcp("spanner", "instances/i"), gcp("spanner", "instances/i/databases/d")}},
		{"gcp", "Firestore", "database", []string{"google_firestore_database"}, []string{gcp("firestore", "databases/d")}},
		{"gcp", "AlloyDB", "database", []string{"google_alloydb_cluster"}, nil},
		{"gcp", "Healthcare API", "database", []string{"google_healthcare_dataset"}, []string{gcp("healthcare", "locations/l/datasets/d")}},
		{"gcp", "Dataproc Metastore", "database", []string{"google_dataproc_metastore_service"}, []string{gcp("metastore", "locations/l/services/s")}},
		{"gcp", "Dataproc", "service", []string{"google_dataproc_cluster"}, nil},
		{"gcp", "Dataflow", "service", []string{"google_dataflow_job", "google_dataflow_flex_template_job"}, []string{gcp("dataflow", "locations/l/jobs/j")}},
		{"gcp", "Data Fusion", "service", []string{"google_data_fusion_instance"}, []string{gcp("datafusion", "locations/l/instances/i")}},
		{"gcp", "Cloud Composer", "service", []string{"google_composer_environment"}, []string{gcp("composer", "locations/l/environments/e")}},
		{"gcp", "Datastream", "service", []string{"google_datastream_stream"}, []string{gcp("datastream", "locations/l/streams/s")}},
		{"gcp", "Memorystore", "cache", []string{"google_redis_instance", "google_redis_cluster", "google_memorystore_instance", "google_memcache_instance"},
			[]string{gcp("redis", "locations/l/instances/i"), gcp("memorystore", "locations/l/instances/i"), gcp("memcache", "locations/l/instances/i")}},
		{"gcp", "Vertex AI dataset", "storage", []string{"google_vertex_ai_dataset"}, nil},
		{"gcp", "Managed Kafka", "queue", []string{"google_managed_kafka_cluster"}, nil},
		{"gcp", "Cloud Tasks", "queue", []string{"google_cloud_tasks_queue"},
			[]string{"projects/p/locations/l/queues/q", gcp("cloudtasks", "locations/l/queues/q")}},
	}
	for _, tc := range cases {
		check := func(ref, typ string) {
			r := cat.Resolve(ref, typ)
			if !r.Matched || r.Cloud != tc.cloud || r.Service != tc.service || r.Kind != tc.kind || r.GroupKind != "" {
				t.Errorf("ref=%q type=%q: want %s %q %s, got %+v", ref, typ, tc.cloud, tc.service, tc.kind, r)
			}
		}
		for _, typ := range tc.types {
			check("", typ)
		}
		for _, ref := range tc.refs {
			check(ref, "")
		}
	}

	// Some ids are shared between services. The type, or the API in a GCP self
	// link, settles which one it is.
	for _, tc := range []struct{ ref, typ, service, kind string }{
		{"arn:aws:rds:eu-central-1:1:cluster:c", "aws_docdb_cluster", "DocumentDB", "database"},
		{"arn:aws:rds:eu-central-1:1:cluster:c", "aws_neptune_cluster", "Neptune", "database"},
		{"projects/p/locations/l/clusters/c", "google_alloydb_cluster", "AlloyDB", "database"},
		{gcp("alloydb", "locations/l/clusters/c"), "", "AlloyDB", "database"},
		{"projects/p/regions/r/clusters/c", "google_dataproc_cluster", "Dataproc", "service"},
		{gcp("dataproc", "regions/r/clusters/c"), "", "Dataproc", "service"},
		{"projects/p/locations/l/clusters/c", "google_managed_kafka_cluster", "Managed Kafka", "queue"},
		{gcp("managedkafka", "locations/l/clusters/c"), "", "Managed Kafka", "queue"},
		{"projects/p/locations/l/clusters/c", "google_redis_cluster", "Memorystore", "cache"},
		{gcp("redis", "locations/l/clusters/c"), "", "Memorystore", "cache"},
		{"projects/p/locations/l/services/s", "google_dataproc_metastore_service", "Dataproc Metastore", "database"},
		{"projects/p/locations/l/datasets/d", "google_healthcare_dataset", "Healthcare API", "database"},
		{"projects/p/locations/l/datasets/d", "google_vertex_ai_dataset", "Vertex AI dataset", "storage"},
		{"projects/p/datasets/d/tables/t", "google_bigquery_table", "BigQuery", "database"},
		{"projects/p/instances/i/tables/t", "google_bigtable_table", "Bigtable", "database"},
	} {
		if r := cat.Resolve(tc.ref, tc.typ); r.Service != tc.service || r.Kind != tc.kind {
			t.Errorf("%s %s: got %+v", tc.ref, tc.typ, r)
		}
	}
	// Dataset ids are shared by BigQuery, Healthcare and Vertex AI, and BigQuery
	// and Bigtable table ids give the same key, so none is guessed from the id
	// alone. The same holds for instances (Spanner, Bigtable, Cloud SQL), jobs
	// (Dataflow, Cloud Run) and databases (Spanner, Firestore), and a Glue ARN
	// of another type is not a job, a crawler or a database.
	for _, ref := range []string{
		"projects/p/datasets/d",
		"projects/p/locations/l/datasets/d",
		"projects/p/datasets/d/tables/t",
		"projects/p/instances/i/tables/t",
		"projects/p/instances/i",
		"projects/p/locations/l/jobs/j",
		"projects/p/databases/d",
		aws("glue", "workflow/nightly"),
	} {
		if r := cat.Resolve(ref, ""); r.Matched {
			t.Errorf("%s: must not be guessed, got %+v", ref, r)
		}
	}
}

func TestCustomCatalog(t *testing.T) {
	cat, err := LoadCatalog(`[
	  {"match": ["type:acme_pricing"], "cloud": "acme", "service": "Pricing engine", "kind": "service"},
	  {"match": ["aws:kafka:cluster"], "service": "Kafka (MSK)"}
	]`)
	if err != nil {
		t.Fatal(err)
	}
	if r := cat.Resolve("", "acme_pricing"); !r.Matched || r.Cloud != "acme" || r.Kind != "service" {
		t.Errorf("custom type: %+v", r)
	}
	// override only the label; kind and cloud still come from the built-in entry
	r := cat.Resolve("arn:aws:kafka:eu-central-1:1:cluster/events/uuid", "")
	if r.Service != "Kafka (MSK)" || r.Kind != "queue" || r.Cloud != "aws" {
		t.Errorf("override merge: %+v", r)
	}

	for bad, want := range map[string]string{
		`{"match": []}`:                                "JSON array",
		`[{"match": []}]`:                              "at least one key",
		`[{"match": ["no-colon"]}]`:                    "must look like",
		`[{"match": ["type:x"], "kind": "spaceship"}]`: "must be one of",
	} {
		if _, err := LoadCatalog(bad); err == nil || !strings.Contains(err.Error(), want) {
			t.Errorf("%s: want error containing %q, got %v", bad, want, err)
		}
	}
}
