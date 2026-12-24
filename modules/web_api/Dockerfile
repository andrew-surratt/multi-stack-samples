# Use the official Node.js image as the base image
FROM node:25

# Set the working directory inside the container
WORKDIR /usr/src/app

# Download the Amazon RDS CA bundle for verified database connections
RUN curl --fail --location --silent --show-error \
  https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem \
  --output /usr/src/app/rds-ca-bundle.pem
ENV RDS_CA_BUNDLE_PATH=/usr/src/app/rds-ca-bundle.pem

# Copy package.json and package-lock.json to the working directory
COPY package*.json ./

# Install the application dependencies
RUN npm install

# Copy the rest of the application files
COPY . .

# Build the NestJS application
RUN npm run build

# Command to run the application
CMD ["node", "dist/main"]
