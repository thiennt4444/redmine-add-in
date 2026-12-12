NAME=redmine-capacity-dev
IMG=redmine-capacity:dev
build: ; docker build -f Dockerfile.dev -t $(IMG) .
up:
	docker run -d --name $(NAME) -p 127.0.0.1:3000:3000 \
	  -v $(CURDIR)/plugin/redmine_capacity:/usr/src/redmine/plugins/redmine_capacity $(IMG)
down: ; docker rm -f $(NAME)
logs: ; docker logs -f $(NAME)
test:
	docker exec -e RAILS_ENV=test $(NAME) sh -c "rm -f sqlite/test.db && bundle exec rake db:migrate redmine:plugins:migrate && bundle exec rake redmine:plugins:test NAME=redmine_capacity"
