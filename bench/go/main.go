package main

import (
	"flag"
	"log"
	"net/http"

	graphql "github.com/graph-gophers/graphql-go"
	"github.com/graph-gophers/graphql-go/relay"
)

// Same schema and rows as src/schema.zig. The query text is parsed on every request.
const schemaText = `
  type Book {
    id: ID!
    title: String!
    author: String!
  }
  type Query {
    hello: String!
    book(id: ID!): Book
    books: [Book!]!
  }
`

type bookData struct {
	id     string
	title  string
	author string
}

var catalog = []bookData{
	{"1", "The Left Hand of Darkness", "Ursula K. Le Guin"},
	{"2", "Kindred", "Octavia E. Butler"},
	{"3", "The Dispossessed", "Ursula K. Le Guin"},
}

type book struct{ b bookData }

func (b *book) ID() graphql.ID { return graphql.ID(b.b.id) }
func (b *book) Title() string  { return b.b.title }
func (b *book) Author() string { return b.b.author }

type query struct{}

func (query) Hello() string { return "Hello from bolt" }

func (query) Book(args struct{ ID graphql.ID }) *book {
	id := string(args.ID)
	for i := range catalog {
		if catalog[i].id == id {
			return &book{b: catalog[i]}
		}
	}
	return nil
}

func (query) Books() []*book {
	out := make([]*book, len(catalog))
	for i := range catalog {
		out[i] = &book{b: catalog[i]}
	}
	return out
}

func main() {
	port := flag.String("port", "8091", "listen port")
	flag.Parse()

	schema := graphql.MustParseSchema(schemaText, &query{})
	mux := http.NewServeMux()
	mux.Handle("/graphql", &relay.Handler{Schema: schema})

	addr := "127.0.0.1:" + *port
	log.Printf("graphql-go on http://%s/graphql", addr)
	log.Fatal(http.ListenAndServe(addr, mux))
}
